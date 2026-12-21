import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/blaster.dart';
import '../game/duel.dart';
import '../network/client.dart';
import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/settings.dart';

/// Room Duel arena: 2-4 players from a LAN room fight each other.
/// Enemy players are targeted through the marker tag they wear/hold
/// (host #0, others #1 #2 #3). The host is authoritative for HP/rounds;
/// every phone shows PUBG-style damage feedback when its player is hit.
class DuelArenaScreen extends StatefulWidget {
  const DuelArenaScreen({super.key, required this.client, this.visionService});
  final Client client;
  final NativeVisionService? visionService;

  @override
  State<DuelArenaScreen> createState() => _DuelArenaScreenState();
}

class _DuelArenaScreenState extends State<DuelArenaScreen>
    with SingleTickerProviderStateMixin {
  late final NativeVisionService _vision =
      widget.visionService ?? NativeVisionService();
  final Settings _prefs = Settings.current;
  late final AnimationController _hurt = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  void Function()? _prevChanged;
  int _energy = 100;
  bool _reloading = false;
  int _nextFireMs = 0;
  int _lastEventSeq = -1;
  int _lastMyHp = DuelMatch.maxHp;
  String _feedback = 'Aim at an enemy player and FIRE!';
  String _killFeed = '';
  int _lastTargetId = -1;
  int _hitmarkerUntilMs = 0;
  final Map<int, int> _markerSeenAtMs = {};
  Timer? _reloadTimer;

  Client get _c => widget.client;
  DuelMatch? get _duel => _c.duel;
  DuelPlayerState? get _me => _duel?.player(_c.id);
  BlasterType get _blaster => _prefs.blaster;

  @override
  void initState() {
    super.initState();
    _energy = _blaster.maxEnergy;
    _prevChanged = _c.changed;
    _c.changed = () {
      _prevChanged?.call();
      _onDuelUpdate();
    };
    if (widget.visionService == null) {
      _vision.start(
          targetFps: _prefs.batterySaver ? 8 : _prefs.detectionFps);
    }
    _onDuelUpdate(initial: true);
  }

  @override
  void dispose() {
    _c.changed = _prevChanged;
    _reloadTimer?.cancel();
    _hurt.dispose();
    if (widget.visionService == null) _vision.dispose();
    super.dispose();
  }

  Future<void> _sfx(String name, {double volume = 0.85}) async {
    final vol = _prefs.effectiveEffectsVolume * volume;
    if (vol <= 0) return;
    try {
      await FlameAudio.play(name, volume: vol.clamp(0.0, 1.0));
    } on Object {
      // Ignore audio failures in headless/test runs.
    }
  }

  String _nameOf(int id) =>
      _duel?.player(id)?.name ?? 'Player $id';

  void _onDuelUpdate({bool initial = false}) {
    final d = _duel;
    if (!mounted) return;
    if (d == null) {
      setState(() {});
      return;
    }
    final myHp = _me?.hp ?? DuelMatch.maxHp;
    final newEvent = d.eventSeq != _lastEventSeq && d.lastTarget >= 0;
    if (!initial && newEvent) {
      if (d.lastEliminated) {
        _killFeed =
            '${_nameOf(d.lastShooter)} eliminated ${_nameOf(d.lastTarget)}'
            '${d.lastHeadshot ? ' (HEADSHOT)' : ''}';
      }
      if (d.lastTarget == _c.id) {
        // I got hit: blood vignette + blur pulse + shake + sound.
        _hurt.forward(from: 0);
        _sfx('hit.wav', volume: 1.0);
        if (_prefs.haptic) HapticFeedback.heavyImpact();
        _feedback = d.lastEliminated
            ? 'ELIMINATED by ${_nameOf(d.lastShooter)}!'
            : 'HIT by ${_nameOf(d.lastShooter)}! -${d.lastDamage} HP'
                '${d.lastHeadshot ? ' HEADSHOT!' : ''}';
      } else if (d.lastShooter == _c.id) {
        _sfx('hit.wav', volume: 0.8);
        _feedback = d.lastEliminated
            ? 'KILL! ${_nameOf(d.lastTarget)} eliminated'
            : '${d.lastHeadshot ? 'HEADSHOT' : 'HIT'} '
                '${_nameOf(d.lastTarget)} -${d.lastDamage} HP '
                '(${d.player(d.lastTarget)?.hp ?? 0}/100)';
      }
    }
    if (!initial && myHp > _lastMyHp) {
      _feedback = 'Round ${d.round} — FIGHT!';
    }
    _lastEventSeq = d.eventSeq;
    _lastMyHp = myHp;
    setState(() {});
  }

  void _startReload() {
    if (_reloading || _energy >= _blaster.maxEnergy) return;
    setState(() {
      _reloading = true;
      _feedback = 'Reloading ${_blaster.label}…';
    });
    _reloadTimer?.cancel();
    _reloadTimer = Timer(Duration(milliseconds: _blaster.reloadMs), () {
      if (!mounted) return;
      setState(() {
        _reloading = false;
        _energy = _blaster.maxEnergy;
      });
    });
  }

  void _fire() {
    final d = _duel;
    final me = _me;
    if (d == null || me == null || _reloading) return;
    if (d.phase != DuelPhase.fighting) return;
    if (!me.alive) {
      setState(() => _feedback = 'You are eliminated — spectating this round.');
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now < _nextFireMs) return;
    if (_energy < _blaster.energyPerShot) {
      _startReload();
      return;
    }
    _nextFireMs = now + _blaster.cooldownMs;
    setState(() => _energy = math.max(0, _energy - _blaster.energyPerShot));
    _sfx('fire.wav', volume: 0.95);
    if (_prefs.haptic) HapticFeedback.lightImpact();

    final frame = _vision.frameNotifier.value;
    final tracker = _vision.markerTracker;
    DetectedMarker? target;
    var best = double.infinity;
    var targetCenterY = 0.5;
    var sawEnemyMarker = false;
    for (final det in frame.markers) {
      if (det.id == _c.id || det.id > 3) continue;
      final enemy = d.player(det.id);
      if (enemy == null || !enemy.alive) continue;
      sawEnemyMarker = true;
      _markerSeenAtMs[det.id] = now;
      final (dxPt, dyPt) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final dx = dxPt - 0.5;
      final dy = dyPt - 0.5;
      final dist = math.sqrt(dx * dx + dy * dy);
      // Generous whole-body zone: anywhere near the enemy counts.
      final aimRadius = 0.48 + (_blaster.hitBonusDegrees * 0.015);
      if (dist < aimRadius && dist < best) {
        best = dist;
        target = det;
        targetCenterY = dyPt;
      }
    }
    if (target == null && sawEnemyMarker) {
      setState(() => _feedback = 'MISS — enemy seen, aim closer to their body!');
      return;
    }
    if (target == null) {
      // Light Wars-style fallback: no marker tag detected (not worn/printed
      // or camera missed it). Firing at the enemy in front of you still
      // counts as a body hit on your current opponent, so a real fight
      // never becomes firing with zero damage.
      final victimId = pickFallbackTarget(d, _c.id, _lastTargetId);
      if (victimId == null) {
        setState(() => _feedback = 'No alive opponent.');
        return;
      }
      final victim = d.player(victimId)!;
      _lastTargetId = victim.id;
      _hitmarkerUntilMs = now + 350;
      setState(() => _feedback =
          'HIT ${victim.name} -${DuelMatch.bodyDamage} HP '
          '(${math.max(0, victim.hp - DuelMatch.bodyDamage)}/100)');
      _c.duelHit(victim.id, headshot: false);
      return;
    }
    // Cover occlusion: a registered cover tag in front blocks the shot.
    for (final det in frame.markers) {
      final reg = tracker.activeTarget(det.id);
      if (reg == null || reg.role != MarkerRole.cover) continue;
      final sameLine = (det.yawDeg - target.yawDeg).abs() < 14.0 &&
          (det.pitchDeg - target.pitchDeg).abs() < 14.0;
      if (sameLine && det.distMeters > 0 && det.distMeters < target.distMeters) {
        _sfx('siege/armor.wav', volume: 0.75);
        setState(() => _feedback =
            'BLOCKED BY COVER — ${_nameOf(target!.id)} is hidden!');
        return;
      }
    }
    final headshot = isHeadshotAim(targetCenterY);
    final damage = headshot ? DuelMatch.headshotDamage : DuelMatch.bodyDamage;
    _lastTargetId = target.id;
    _hitmarkerUntilMs = now + 350;
    setState(() => _feedback =
        '${headshot ? 'HEADSHOT' : 'HIT'} ${_nameOf(target!.id)} '
        '-$damage HP (${math.max(0, (d.player(target.id)?.hp ?? 100) - damage)}/100)');
    _c.duelHit(target.id, headshot: headshot);
  }

  @override
  Widget build(BuildContext context) {
    final d = _duel;
    final me = _me;
    final myHp = me?.hp ?? DuelMatch.maxHp;
    final lowHp = me != null && me.alive && myHp <= 30;
    return Scaffold(
      backgroundColor: const Color(0xFF070D18),
      body: AnimatedBuilder(
        animation: _hurt,
        builder: (context, child) {
          final t = _hurt.value;
          final shake = t == 0 || t == 1
              ? 0.0
              : math.sin(t * math.pi * 8) * 10 * (1 - t);
          return Transform.translate(offset: Offset(shake, shake * 0.6), child: child);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            ValueListenableBuilder<int?>(
              valueListenable: _vision.textureIdNotifier,
              builder: (_, textureId, __) {
                if (textureId == null) {
                  return const ColoredBox(
                    color: Color(0xFF0B1220),
                    child: Center(
                      child: Text(
                        'CAMERA PREVIEW\nGrant camera permission to target enemy tags',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Color(0xFF94A3B8)),
                      ),
                    ),
                  );
                }
                return Texture(textureId: textureId);
              },
            ),
            IgnorePointer(
              child: ValueListenableBuilder<VisionFrame>(
                valueListenable: _vision.frameNotifier,
                builder: (_, frame, __) => CustomPaint(
                  painter: _DuelOverlayPainter(
                    frame: frame,
                    duel: d,
                    myId: _c.id,
                    reticleColor: Color(_blaster.colorArgb),
                    hitmarker: DateTime.now().millisecondsSinceEpoch < _hitmarkerUntilMs,
                  ),
                ),
              ),
            ),
            // PUBG-style damage feedback: blood vignette + blur pulse.
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _hurt,
                builder: (_, __) {
                  final t = _hurt.value;
                  final flash = t == 0 ? 0.0 : (1 - t) * 0.85;
                  final strength = math.max(flash, lowHp ? 0.45 : 0.0);
                  if (strength <= 0) return const SizedBox.shrink();
                  return Stack(fit: StackFit.expand, children: [
                    if (flash > 0.05)
                      BackdropFilter(
                        filter: ui.ImageFilter.blur(
                            sigmaX: 6 * flash, sigmaY: 6 * flash),
                        child: const SizedBox.expand(),
                      ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 1.05,
                          colors: [
                            Colors.red.withValues(alpha: 0.05 * strength),
                            Colors.red.withValues(alpha: 0.35 * strength),
                            const Color(0xFF8B0000)
                                .withValues(alpha: 0.9 * strength),
                          ],
                          stops: const [0.45, 0.78, 1.0],
                        ),
                      ),
                    ),
                  ]);
                },
              ),
            ),
            if (me != null && !me.alive && d?.phase == DuelPhase.fighting)
              const IgnorePointer(
                child: ColoredBox(color: Color(0x66000000)),
              ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(spacing: 6, runSpacing: 6, children: [
                          _badge(
                              'ROUND ${d?.round ?? 1} • FIRST TO 3',
                              const Color(0xFFFACC15)),
                          _badge('YOU #${_c.id}  HP $myHp/100',
                              lowHp ? Colors.redAccent : const Color(0xFF4ADE80)),
                          if (_killFeed.isNotEmpty)
                            _badge(_killFeed, const Color(0xFFFF8A80)),
                        ]),
                        const SizedBox(height: 6),
                        if (d != null)
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final p in d.players.values)
                              _badge(
                                '${p.id == _c.id ? 'YOU' : p.name} #${p.id} '
                                '${p.alive ? 'HP ${p.hp}' : 'DEAD'} '
                                '• Wins ${p.roundWins} • Kills ${p.kills}',
                                p.alive
                                    ? Colors.white
                                    : const Color(0xFF94A3B8),
                              ),
                          ]),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: myHp / DuelMatch.maxHp,
                          minHeight: 10,
                          backgroundColor: const Color(0xAA0B1220),
                          valueColor: AlwaysStoppedAnimation<Color>(
                              lowHp ? Colors.red : const Color(0xFF4ADE80)),
                        ),
                      ],
                    ),
                    if (d?.phase == DuelPhase.roundOver)
                      _banner(
                        '${_nameOf(d!.roundWinner)} WINS ROUND ${d.round}!\n'
                        'Next round in ${_c.duelCountdown}…',
                        const Color(0xFFFACC15),
                      )
                    else if (d?.phase == DuelPhase.matchOver)
                      Column(mainAxisSize: MainAxisSize.min, children: [
                        _banner(
                          '🏆 ${_nameOf(d!.matchWinner)} WINS THE MATCH!\n'
                          '${d.players.values.map((p) => '${p.name}: ${p.roundWins} round wins, ${p.kills} kills').join('\n')}',
                          const Color(0xFF34FFA0),
                        ),
                        const SizedBox(height: 10),
                        if (_c.host != null)
                          FilledButton(
                            onPressed: _c.host!.rematch,
                            child: const Text('Back to lobby / Rematch'),
                          )
                        else
                          const Text('Host can reopen the lobby for a rematch.',
                              style: TextStyle(color: Colors.white)),
                      ])
                    else if (me != null && !me.alive)
                      _banner('ELIMINATED\nSpectating — last player alive wins the round',
                          Colors.redAccent),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LinearProgressIndicator(
                          value: _energy / _blaster.maxEnergy,
                          minHeight: 6,
                          backgroundColor: const Color(0xAA0B1220),
                          valueColor: AlwaysStoppedAnimation<Color>(
                              Color(_blaster.colorArgb)),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xCC0B1220),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$_feedback   |   ${_blaster.label} $_energy%',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _startReload,
                              icon: const Icon(Icons.bolt, size: 16),
                              label:
                                  Text(_reloading ? 'Reloading…' : 'Reload'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFFF4D2E),
                                foregroundColor: Colors.white,
                                minimumSize: const Size(130, 56),
                              ),
                              onPressed: _fire,
                              icon: const Icon(Icons.gps_fixed),
                              label: const Text('FIRE',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xD80B1220),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color),
        ),
        child: Text(text,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w800)),
      );

  Widget _banner(String text, Color color) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xE60B1220),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color, width: 2),
        ),
        child: Text(text,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: color, fontSize: 18, fontWeight: FontWeight.w900)),
      );
}

class _DuelOverlayPainter extends CustomPainter {
  _DuelOverlayPainter({
    required this.frame,
    required this.duel,
    required this.myId,
    required this.reticleColor,
    this.hitmarker = false,
  });
  final VisionFrame frame;
  final DuelMatch? duel;
  final int myId;
  final Color reticleColor;
  final bool hitmarker;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final reticle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = reticleColor;
    canvas.drawCircle(Offset(cx, cy), 24, reticle);
    canvas.drawLine(Offset(cx - 34, cy), Offset(cx + 34, cy), reticle);
    canvas.drawLine(Offset(cx, cy - 34), Offset(cx, cy + 34), reticle);
    if (hitmarker) {
      final hm = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = Colors.redAccent;
      for (final (ox, oy) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
        canvas.drawLine(Offset(cx + ox * 14, cy + oy * 14),
            Offset(cx + ox * 30, cy + oy * 30), hm);
      }
    }

    for (final det in frame.markers) {
      if (det.id > 3) continue;
      final enemy = duel?.player(det.id);
      final isMe = det.id == myId;
      final color = isMe
          ? const Color(0xFF38BDF8)
          : (enemy?.alive ?? true)
              ? Colors.redAccent
              : const Color(0xFF94A3B8);
      final (tx, ty) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final center = Offset(tx * size.width, ty * size.height);
      canvas.drawCircle(
          center,
          34,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = color);
      final label = isMe
          ? 'YOU #${det.id}'
          : '${enemy?.name ?? 'Player ${det.id}'} #${det.id} '
              'HP ${enemy?.hp ?? 100}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w900,
            backgroundColor: const Color(0xAA000000),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - 58));
      // HP bar above the enemy body/tag.
      if (!isMe && enemy != null) {
        const w = 76.0;
        final left = center.dx - w / 2;
        final top = center.dy - 42;
        canvas.drawRect(Rect.fromLTWH(left, top, w, 8),
            Paint()..color = const Color(0xAA000000));
        canvas.drawRect(
            Rect.fromLTWH(left, top, w * (enemy.hp / DuelMatch.maxHp), 8),
            Paint()
              ..color =
                  enemy.hp <= 30 ? Colors.red : const Color(0xFF4ADE80));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DuelOverlayPainter old) =>
      old.frame != frame || old.duel != duel || old.myId != myId || old.hitmarker != hitmarker;
}
