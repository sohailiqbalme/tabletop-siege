import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/blaster.dart';
import '../game/duel.dart';
import '../game/heading_targeting.dart';
import '../game/person_gate.dart';
import '../network/client.dart';
import '../services/aim_service.dart';
import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/settings.dart';

/// Room Duel arena (v6, Light Wars-style): 2-3 players FFA, 4 = 2v2.
///
/// Heading targeting: face your opponent / arena centre and tap
/// CALIBRATE; that direction becomes heading 0. Shots hit inside a
/// generous cone around the opponent's relative direction and MISS
/// (with feedback) when aiming away. If heading data is unavailable,
/// uncalibrated or stale, the v5 centred-aim fallback applies so firing
/// never does nothing. Marker-tag lock (camera sees the enemy tag near
/// the crosshair) also counts and enables headshots. Host is
/// authoritative for cone, gun damage, HP, teams, rounds and the clock.
///
/// v8 PERSON GATE: a shot damages only when ML Kit pose detection sees
/// a person at the crosshair (or the opponent tag is locked) AND the
/// heading agrees that direction is the opponent. Firing at walls,
/// floor or random objects is a MISS — no more damage from anywhere.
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
  late final AimService _aim =
      AimService(sensitivity: _prefs.sensitivity, invert: _prefs.invert);
  late final AnimationController _hurt = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  void Function()? _prevChanged;
  int _ammo = 12;
  bool _reloading = false;
  bool _aimHeld = false;
  bool _fireHeld = false;
  bool _calibrated = false;
  bool _calibrationDismissed = false;
  int _nextFireMs = 0;
  int _lastEventSeq = -1;
  int _lastMissSeq = 0;
  String _feedback = 'Face your opponent, tap CALIBRATE, then FIRE!';
  final List<String> _killFeed = [];
  int _lastTargetId = -1;
  int _lastRound = 1;
  bool _matchSoundPlayed = false;
  int _hitmarkerUntilMs = 0;
  int _hitDirUntilMs = 0;
  double _hitDirDeg = 0;
  Timer? _reloadTimer;
  Timer? _tickTimer;
  Timer? _fireTimer;
  // v8 person-detection smoothing: last seen persons + when (500ms grace
  // so one dropped ML Kit frame does not eat a legit shot).
  List<PersonBox> _lastPersons = const [];
  int _lastPersonMs = 0;
  void Function()? _frameListener;

  Client get _c => widget.client;
  DuelMatch? get _duel => _c.duel;
  DuelPlayerState? get _me => _duel?.player(_c.id);
  BlasterType get _blaster => _prefs.blaster;

  @override
  void initState() {
    super.initState();
    _ammo = _blaster.magazineSize;
    _prevChanged = _c.changed;
    _c.changed = () {
      _prevChanged?.call();
      _onDuelUpdate();
    };
    _aim.select(_prefs.mode);
    _aim.resume();
    if (widget.visionService == null) {
      _vision.start(
          targetFps: _prefs.batterySaver ? 8 : _prefs.detectionFps);
    }
    _frameListener = () {
      final persons = _vision.frameNotifier.value.persons;
      if (persons.isNotEmpty) {
        _lastPersons = persons;
        _lastPersonMs = DateTime.now().millisecondsSinceEpoch;
      }
    };
    _vision.frameNotifier.addListener(_frameListener!);
    // Heading broadcast (~4/s) + HUD refresh; sensitivity applies live.
    _tickTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      _aim.sensitivity = _prefs.sensitivity;
      if (_ammo > _blaster.magazineSize) _ammo = _blaster.magazineSize;
      _c.sendHeading(_aim.myAngle, calibrated: _calibrated);
      setState(() {});
    });
    _onDuelUpdate(initial: true);
  }

  @override
  void dispose() {
    _c.changed = _prevChanged;
    _reloadTimer?.cancel();
    _tickTimer?.cancel();
    _fireTimer?.cancel();
    if (_frameListener != null) {
      _vision.frameNotifier.removeListener(_frameListener!);
    }
    _hurt.dispose();
    _aim.dispose();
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

  String _nameOf(int id) => _duel?.player(id)?.name ?? 'Player $id';

  void _pushFeed(String line) {
    _killFeed.insert(0, line);
    if (_killFeed.length > 3) _killFeed.removeLast();
  }

  void _onDuelUpdate({bool initial = false}) {
    final d = _duel;
    if (!mounted) return;
    if (d == null) {
      setState(() {});
      return;
    }
    final myHp = _me?.hp ?? DuelMatch.maxHp; // tracked for transitions
    if (!initial && d.missSeq != _lastMissSeq && d.lastMissShooter == _c.id) {
      _feedback = 'MISS — turn toward ${_nameOf(d.lastMissTarget)} and fire!';
      _pushFeed('You missed ${_nameOf(d.lastMissTarget)} (aiming away)');
    }
    _lastMissSeq = d.missSeq;
    final newEvent = d.eventSeq != _lastEventSeq && d.lastTarget >= 0;
    if (!initial && newEvent) {
      if (d.lastEliminated) {
        _pushFeed(
            '${_nameOf(d.lastShooter)} eliminated ${_nameOf(d.lastTarget)}'
            '${d.lastHeadshot ? ' (HEADSHOT)' : ''}');
      } else {
        _pushFeed(
            '${_nameOf(d.lastShooter)} hit ${_nameOf(d.lastTarget)} -${d.lastDamage}');
      }
      if (d.lastTarget == _c.id) {
        _hurt.forward(from: 0);
        _sfx(d.lastEliminated ? 'siege/defeat.wav' : 'hit.wav', volume: 1.0);
        if (_prefs.haptic) HapticFeedback.heavyImpact();
        // Hit-direction indicator: where the shooter sits relative to
        // where I am aiming now (0 = ahead, + = right, 180 = behind).
        final ids = d.players.keys.toList()..sort();
        final bearing = relativeBearingDeg(
            ids.indexOf(_c.id), ids.indexOf(d.lastShooter), ids.length);
        _hitDirDeg = damageDirectionDeg(
            victimAimDeg: _aim.myAngle,
            shooterBearingDeg: bearing,
            victimCalibrated: _calibrated);
        _hitDirUntilMs = DateTime.now().millisecondsSinceEpoch + 1000;
        _feedback = d.lastEliminated
            ? 'ELIMINATED by ${_nameOf(d.lastShooter)}!'
            : 'HIT by ${_nameOf(d.lastShooter)}! -${d.lastDamage} HP'
                '${d.lastHeadshot ? ' HEADSHOT!' : ''}';
      } else if (d.lastShooter == _c.id) {
        _sfx(d.lastEliminated ? 'siege/blast.wav' : 'hit.wav', volume: 0.9);
        _feedback = d.lastEliminated
            ? 'KILL! ${_nameOf(d.lastTarget)} eliminated'
            : '${d.lastHeadshot ? 'HEADSHOT' : 'HIT'} '
                '${_nameOf(d.lastTarget)} -${d.lastDamage} HP '
                '(${d.player(d.lastTarget)?.hp ?? 0}/100)';
      }
    }
    if (_ammo > _blaster.magazineSize) _ammo = _blaster.magazineSize;
    // New round: refill ammo even if HP never dropped (untouched round
    // winner used to start the next round with a half-empty magazine),
    // and drop any reload / held FIRE carried over the break.
    if (!initial && d.round != _lastRound && d.phase == DuelPhase.fighting) {
      _feedback = 'Round ${d.round} — FIGHT!';
      _ammo = _blaster.magazineSize;
      _reloading = false;
      _reloadTimer?.cancel();
      _fireHeld = false;
      _aimHeld = false;
      _fireTimer?.cancel();
    }
    _lastRound = d.round;
    if (d.phase != DuelPhase.fighting || !(_me?.alive ?? true)) {
      _fireHeld = false;
      _aimHeld = false;
      _fireTimer?.cancel();
    }
    if (d.phase == DuelPhase.matchOver) {
      if (!_matchSoundPlayed) {
        _matchSoundPlayed = true;
        if (!initial) {
          final me = _me;
          final iWon = d.teamMode
              ? (me != null && me.team == d.matchWinnerTeam)
              : d.matchWinner == _c.id;
          _sfx(iWon ? 'siege/victory.wav' : 'siege/defeat.wav', volume: 1.0);
        }
      }
    } else {
      _matchSoundPlayed = false;
    }
    _lastEventSeq = d.eventSeq;
    // myHp kept in sync via _me on every snapshot.
    assert(myHp >= 0);
    setState(() {});
  }

  void _calibrate() {
    _aim.recenter();
    setState(() {
      _calibrated = true;
      _calibrationDismissed = true;
      _feedback = 'Calibrated! Aim at your opponent and FIRE!';
    });
    _c.sendHeading(0, calibrated: true);
    if (_prefs.haptic) HapticFeedback.mediumImpact();
  }

  void _startReload({bool auto = false}) {
    if (_reloading) return;
    final d = _duel;
    if (d == null || d.phase != DuelPhase.fighting || !(_me?.alive ?? false)) {
      if (!auto) {
        setState(() => _feedback = 'Reload when the next round starts.');
      }
      return;
    }
    if (_ammo >= _blaster.magazineSize) {
      if (!auto) setState(() => _feedback = 'Magazine full — FIRE!');
      return;
    }
    // Capture the gun being reloaded: switching guns mid-reload must not
    // conjure a bigger magazine than the one that was reloaded.
    final reloadingGun = _blaster;
    setState(() {
      _reloading = true;
      _feedback = 'Reloading ${reloadingGun.label}…';
    });
    _reloadTimer?.cancel();
    _reloadTimer = Timer(Duration(milliseconds: reloadingGun.reloadMs), () {
      if (!mounted) return;
      setState(() {
        _reloading = false;
        _ammo = math.min(reloadingGun.magazineSize, _blaster.magazineSize);
        _feedback = '${_blaster.label} reloaded — FIGHT!';
      });
    });
  }

  /// Persons visible now, with 500ms smoothing over dropped frames.
  List<PersonBox> _personsNow(int nowMs) {
    final frame = _vision.frameNotifier.value;
    if (frame.persons.isNotEmpty) return frame.persons;
    if (nowMs - _lastPersonMs <= 500) return _lastPersons;
    return const [];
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
    if (_ammo <= 0) {
      _startReload();
      return;
    }
    _nextFireMs = now + _blaster.cooldownMs;
    setState(() => _ammo = math.max(0, _ammo - 1));
    _sfx('fire.wav', volume: 0.95);
    if (_prefs.haptic) HapticFeedback.lightImpact();
    if (_ammo == 0) {
      // Auto-reload after the last round so the demo never stalls.
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) _startReload(auto: true);
      });
    }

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
      if (d.teamMode && enemy.team >= 0 && enemy.team == me.team) continue;
      sawEnemyMarker = true;
      final (dxPt, dyPt) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final dx = dxPt - 0.5;
      final dy = dyPt - 0.5;
      final dist = math.sqrt(dx * dx + dy * dy);
      final aimRadius =
          0.48 + (_blaster.hitBonusDegrees * 0.015) + (_aimHeld ? 0.05 : 0);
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
      // v8 PERSON GATE: no opponent tag locked, so ML Kit must see a
      // person at the crosshair AND heading must agree it is the
      // opponent. Random objects/walls/floor = MISS, no claim sent.
      final victimId = pickFallbackTarget(d, _c.id, _lastTargetId);
      if (victimId == null) {
        setState(() => _feedback = 'No alive opponent.');
        return;
      }
      final victim = d.player(victimId)!;
      final ids = d.players.keys.toList()..sort();
      final bearing = relativeBearingDeg(
          ids.indexOf(_c.id), ids.indexOf(victim.id), ids.length);
      final verdict = evaluateHeadingShot(
        aimHeadingDeg: _aim.myAngle,
        targetDirectionDeg: bearing,
        coneDeg: defaultConeDeg +
            _blaster.hitBonusDegrees +
            (_aimHeld ? 8 : 0),
        calibrated: _calibrated,
        sampleAgeMs: _aim.headingAgeMs(now),
      );
      final gate = evaluatePersonGate(
          persons: _personsNow(now), heading: verdict);
      switch (gate.outcome) {
        case PersonGateOutcome.noTarget:
          setState(() => _feedback =
              'NO TARGET — aim at the player, not objects!');
          return;
        case PersonGateOutcome.notOpponent:
          setState(() => _feedback =
              'NOT YOUR OPPONENT — turn toward ${victim.name}!');
          return;
        case PersonGateOutcome.hit:
        case PersonGateOutcome.headshot:
        case PersonGateOutcome.markerHit:
          break;
      }
      _lastTargetId = victim.id;
      final headshot = gate.isHeadshot;
      final damage = _blaster.duelDamageAt(headshot: headshot);
      _hitmarkerUntilMs = now + 350;
      setState(() => _feedback =
          '${headshot ? 'HEADSHOT' : 'HIT'} ${victim.name} '
          '-$damage HP (${math.max(0, victim.hp - damage)}/100)');
      _c.duelHit(victim.id,
          headshot: headshot,
          headingDeg: _aim.myAngle,
          calibrated: _calibrated,
          blasterIndex: _blaster.index,
          aimHeld: _aimHeld);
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
    final damage = _blaster.duelDamageAt(
        headshot: headshot,
        distanceMeters: target.distMeters > 0 ? target.distMeters : null);
    _lastTargetId = target.id;
    _hitmarkerUntilMs = now + 350;
    setState(() => _feedback =
        '${headshot ? 'HEADSHOT' : 'HIT'} ${_nameOf(target!.id)} '
        '-$damage HP (${math.max(0, (d.player(target.id)?.hp ?? 100) - damage)}/100)');
    _c.duelHit(target.id,
        headshot: headshot,
        headingDeg: _aim.myAngle,
        calibrated: _calibrated,
        blasterIndex: _blaster.index,
        distanceMeters: target.distMeters > 0 ? target.distMeters : null,
        aimHeld: _aimHeld,
        markerLock: true);
  }

  bool get _canFight =>
      _duel?.phase == DuelPhase.fighting && (_me?.alive ?? false);

  /// Honest target indicator for the HUD: LOCKED only when a marker tag
  /// is inside the aim radius or the calibrated heading cone covers the
  /// target; a clear MISS ZONE otherwise; TARGET for centred-aim mode.
  (String, Color, bool) _lockInfo() {
    final d = _duel;
    final me = _me;
    if (d == null || me == null || d.phase != DuelPhase.fighting) {
      return ('', Colors.white, false);
    }
    if (!me.alive) return ('ELIMINATED — spectating', Colors.redAccent, false);
    final frame = _vision.frameNotifier.value;
    DetectedMarker? best;
    var bestDist = double.infinity;
    var sawEnemy = false;
    for (final det in frame.markers) {
      if (det.id == _c.id || det.id > 3) continue;
      final enemy = d.player(det.id);
      if (enemy == null || !enemy.alive) continue;
      if (d.teamMode && enemy.team >= 0 && enemy.team == me.team) continue;
      sawEnemy = true;
      final (dxPt, dyPt) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final dx = dxPt - 0.5;
      final dy = dyPt - 0.5;
      final dist = math.sqrt(dx * dx + dy * dy);
      final aimRadius =
          0.48 + (_blaster.hitBonusDegrees * 0.015) + (_aimHeld ? 0.05 : 0);
      if (dist < aimRadius && dist < bestDist) {
        bestDist = dist;
        best = det;
      }
    }
    if (best != null) {
      return ('LOCKED: ${_nameOf(best.id)}', const Color(0xFF34FFA0), true);
    }
    if (sawEnemy) {
      return ('MISS ZONE — aim closer to their body', const Color(0xFFFACC15), false);
    }
    final victimId = pickFallbackTarget(d, _c.id, _lastTargetId);
    if (victimId == null) {
      return ('NO TARGET — no alive opponent', const Color(0xFF94A3B8), false);
    }
    final victim = d.player(victimId)!;
    final ids = d.players.keys.toList()..sort();
    final bearing = relativeBearingDeg(
        ids.indexOf(_c.id), ids.indexOf(victim.id), ids.length);
    final verdict = evaluateHeadingShot(
      aimHeadingDeg: _aim.myAngle,
      targetDirectionDeg: bearing,
      coneDeg:
          defaultConeDeg + _blaster.hitBonusDegrees + (_aimHeld ? 8 : 0),
      calibrated: _calibrated,
      sampleAgeMs: _aim.headingAgeMs(DateTime.now().millisecondsSinceEpoch),
    );
    final persons =
        _personsNow(DateTime.now().millisecondsSinceEpoch);
    final gate = evaluatePersonGate(persons: persons, heading: verdict);
    return switch (gate.outcome) {
      PersonGateOutcome.hit =>
        ('PERSON DETECTED • LOCKED: ${victim.name}',
            const Color(0xFF34FFA0), true),
      PersonGateOutcome.headshot =>
        ('HEADSHOT ZONE: ${victim.name}', const Color(0xFFFF4D2E), true),
      PersonGateOutcome.markerHit =>
        ('LOCKED: ${victim.name}', const Color(0xFF34FFA0), true),
      PersonGateOutcome.notOpponent => (
          'PERSON SEEN — not ${victim.name}, turn toward them',
          const Color(0xFFFACC15),
          false
        ),
      PersonGateOutcome.noTarget => (
          frame.personDetectionAvailable
              ? 'NO TARGET — aim at the player'
              : 'NO TARGET — person detection unavailable',
          const Color(0xFF94A3B8),
          false
        ),
    };
  }

  void _fireDown() {
    _fireHeld = true;
    _fire();
    _fireTimer?.cancel();
    _fireTimer =
        Timer.periodic(Duration(milliseconds: _blaster.cooldownMs), (_) {
      if (_fireHeld) _fire();
    });
  }

  void _fireUp() {
    _fireHeld = false;
    _fireTimer?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final d = _duel;
    final me = _me;
    final myHp = me?.hp ?? DuelMatch.maxHp;
    final lowHp = me != null && me.alive && myHp <= 30;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final flashScale = _prefs.reducedFlash ? 0.35 : 1.0;
    return Scaffold(
      backgroundColor: const Color(0xFF070D18),
      body: AnimatedBuilder(
        animation: _hurt,
        builder: (context, child) {
          final t = _hurt.value;
          final shake = (t == 0 || t == 1 || _prefs.reducedFlash)
              ? 0.0
              : math.sin(t * math.pi * 8) * 10 * (1 - t);
          return Transform.translate(offset: Offset(shake, shake * 0.6), child: child);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (details) {
                final w = MediaQuery.sizeOf(context).width;
                _aim.addDragDelta(details.delta.dx, w, details.delta.dy);
              },
              child: ValueListenableBuilder<int?>(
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
            ),
            IgnorePointer(
              child: ValueListenableBuilder<VisionFrame>(
                valueListenable: _vision.frameNotifier,
                builder: (_, frame, __) => CustomPaint(
                  painter: _DuelOverlayPainter(
                    frame: frame,
                    duel: d,
                    myId: _c.id,
                    reticleColor: _lockInfo().$3
                        ? const Color(0xFF34FFA0)
                        : Color(_blaster.colorArgb),
                    hitmarker: nowMs < _hitmarkerUntilMs,
                    aimHeld: _aimHeld,
                  ),
                ),
              ),
            ),
            // Hit-direction arc (red, points where damage came from).
            if (nowMs < _hitDirUntilMs)
              IgnorePointer(
                child: CustomPaint(
                    painter: _HitDirectionPainter(directionDeg: _hitDirDeg)),
              ),
            // PUBG-style damage feedback: blood vignette + blur pulse.
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _hurt,
                builder: (_, __) {
                  final t = _hurt.value;
                  final flash = (t == 0 ? 0.0 : (1 - t) * 0.85) * flashScale;
                  final strength =
                      math.max(flash, lowHp ? 0.45 * flashScale : 0.0);
                  if (strength <= 0) return const SizedBox.shrink();
                  return Stack(fit: StackFit.expand, children: [
                    if (flash > 0.05 && !_prefs.reducedFlash)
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
            // v8 COMPACT HUD: corners only, camera view stays clear.
            SafeArea(
              child: Stack(
                children: [
                  // Top-left: compact player list.
                  if (d != null)
                    Positioned(
                      left: 8,
                      top: 8,
                      width: 136,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final pl in d.players.values)
                            Container(
                              margin: const EdgeInsets.only(bottom: 4),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xB30B1220),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: !pl.alive
                                        ? const Color(0xFF475569)
                                        : pl.id == _c.id
                                            ? const Color(0xFF34FFA0)
                                            : Colors.redAccent
                                                .withValues(alpha: 0.7)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${pl.id == _c.id ? 'YOU' : pl.name} '
                                    '${pl.alive ? '${pl.hp} HP' : 'DEAD'}'
                                    ' • W${pl.roundWins} K${pl.kills}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 3),
                                  LinearProgressIndicator(
                                    value: pl.hp / DuelMatch.maxHp,
                                    minHeight: 4,
                                    backgroundColor: const Color(0xFF1E293B),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                        pl.hp <= 30
                                            ? Colors.red
                                            : const Color(0xFF4ADE80)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  // Top-centre: round + timer pill.
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _pill(
                        '${d?.teamMode == true ? '2v2 • ' : ''}'
                        'ROUND ${d?.round ?? 1} • '
                        '${formatClock(d?.timeLeftSec ?? DuelMatch.roundLimitSec)}',
                        (d?.timeLeftSec ?? 99) <= 15
                            ? Colors.redAccent
                            : const Color(0xFFFACC15),
                      ),
                    ),
                  ),
                  // Top-right: own HP + kill feed.
                  Positioned(
                    right: 8,
                    top: 8,
                    width: 104,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _pill(
                          'YOU HP $myHp',
                          lowHp
                              ? Colors.redAccent
                              : const Color(0xFF4ADE80),
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: myHp / DuelMatch.maxHp,
                          minHeight: 5,
                          backgroundColor: const Color(0xAA0B1220),
                          valueColor: AlwaysStoppedAnimation<Color>(
                              lowHp ? Colors.red : const Color(0xFF4ADE80)),
                        ),
                        const SizedBox(height: 4),
                        _pill(
                          _calibrated
                              ? '${_aim.myAngle.round()}°'
                              : 'CALIBRATE',
                          _calibrated
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFFFACC15),
                        ),
                        for (final line in _killFeed.take(2))
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              line,
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFFFF8A80),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  shadows: [
                                    Shadow(color: Colors.black, blurRadius: 4)
                                  ]),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // Lock / person status: small pill under top-centre.
                  Align(
                    alignment: Alignment.topCenter,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 42),
                      child: ValueListenableBuilder<VisionFrame>(
                        valueListenable: _vision.frameNotifier,
                        builder: (_, __, ___) {
                          final (label, color, locked) = _lockInfo();
                          if (label.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 300),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xB30B1220),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                    color: color, width: locked ? 2 : 1),
                                boxShadow: locked
                                    ? [
                                        BoxShadow(
                                            color:
                                                color.withValues(alpha: 0.45),
                                            blurRadius: 10)
                                      ]
                                    : null,
                              ),
                              child: Text(
                                locked ? '◎ $label' : label,
                                textAlign: TextAlign.center,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: color,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  // Centre cards (calibration / round / podium / eliminated).
                  if (!_calibrationDismissed &&
                      d?.phase == DuelPhase.fighting)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 330),
                            child: _rise(_calibrationCard())),
                      ),
                    )
                  else if (d?.phase == DuelPhase.roundOver)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: _rise(_banner(
                          '${d!.teamMode && d.roundWinnerTeam >= 0 ? '${DuelMatch.teamLabel(d.roundWinnerTeam)} WINS' : '${_nameOf(d.roundWinner)} WINS'} ROUND ${d.round}!\n'
                          'Next round in ${_c.duelCountdown}…',
                          const Color(0xFFFACC15),
                        )),
                      ),
                    )
                  else if (d?.phase == DuelPhase.matchOver)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 350),
                            child: _rise(_podium(d!))),
                      ),
                    )
                  else if (me != null && !me.alive)
                    const Align(
                      alignment: Alignment(0, -0.35),
                      child: IgnorePointer(
                        child: Text(
                          'ELIMINATED — spectating',
                          style: TextStyle(
                              color: Colors.redAccent,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              shadows: [
                                Shadow(color: Colors.black, blurRadius: 6)
                              ]),
                        ),
                      ),
                    ),
                  // Feedback: compact, above the thumb controls.
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 116,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 320),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xB30B1220),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                                color: Color(_blaster.colorArgb)
                                    .withValues(alpha: 0.7)),
                          ),
                          child: Text(
                            _feedback,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12,
                                color: Colors.white,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Thumb controls: AIM small, FIRE big at thumb corner,
                  // Reload/Calibrate small stacked beside FIRE.
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Builder(builder: (context) {
                      final aimRing = _ringButton(
                        label: 'AIM',
                        icon: Icons.center_focus_strong,
                        color: const Color(0xFF38BDF8),
                        active: _aimHeld && _canFight,
                        size: 64,
                        onDown: () {
                          if (_canFight) setState(() => _aimHeld = true);
                        },
                        onUp: () => setState(() => _aimHeld = false),
                      );
                      final fireRing = _ringButton(
                        label: 'FIRE',
                        icon: Icons.gps_fixed,
                        color: const Color(0xFFFF4D2E),
                        active: _fireHeld && _canFight,
                        size: 92,
                        onDown: _fireDown,
                        onUp: _fireUp,
                      );
                      final ammo = SizedBox(
                        width: 68,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _reloading
                                    ? 'RELOADING'
                                    : '${_blaster.label} $_ammo/${_blaster.magazineSize}',
                                maxLines: 1,
                                style: TextStyle(
                                    color: _ammo == 0
                                        ? Colors.redAccent
                                        : Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    shadows: const [
                                      Shadow(
                                          color: Colors.black, blurRadius: 4)
                                    ]),
                              ),
                              const SizedBox(height: 4),
                              LinearProgressIndicator(
                                value: _ammo / _blaster.magazineSize,
                                minHeight: 5,
                                backgroundColor: const Color(0xAA0B1220),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                    Color(_blaster.colorArgb)),
                              ),
                            ]),
                      );
                      final smallButtons = Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _smallButton(Icons.refresh, 'Reload',
                                const Color(0xFF4ADE80), _startReload),
                            const SizedBox(height: 6),
                            _smallButton(Icons.explore, 'Calibrate',
                                const Color(0xFF38BDF8), _calibrate),
                          ]);
                      final children = _prefs.mirror
                          ? [fireRing, smallButtons, const Spacer(), ammo, aimRing]
                          : [aimRing, ammo, const Spacer(), smallButtons, fireRing];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          for (var i = 0; i < children.length; i++) ...[
                            if (i > 0 && children[i] is! Spacer &&
                                children[i - 1] is! Spacer)
                              const SizedBox(width: 8),
                            children[i],
                          ],
                        ],
                      );
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Cheap one-shot fade/rise entrance (no controller to leak).
  Widget _rise(Widget child) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        builder: (_, t, inner) => Opacity(
          opacity: t,
          child: Transform.translate(
              offset: Offset(0, 14 * (1 - t)), child: inner),
        ),
        child: child,
      );

  /// Match-over podium: sorted standings + one-tap rematch for the host.
  Widget _podium(DuelMatch d) {
    final standings = d.players.values.toList()
      ..sort((a, b) {
        final wins = d.teamMode
            ? d.teamRoundWins[b.team.clamp(0, 1)]
                .compareTo(d.teamRoundWins[a.team.clamp(0, 1)])
            : b.roundWins.compareTo(a.roundWins);
        return wins != 0 ? wins : b.kills.compareTo(a.kills);
      });
    const medals = ['🥇', '🥈', '🥉', '4.'];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xE60B1220),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF34FFA0), width: 2),
        boxShadow: const [BoxShadow(color: Color(0x5534FFA0), blurRadius: 24)],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(
          d.teamMode && d.matchWinnerTeam >= 0
              ? '🏆 TEAM ${DuelMatch.teamLabel(d.matchWinnerTeam)} WINS THE MATCH!'
              : '🏆 ${_nameOf(d.matchWinner)} WINS THE MATCH!',
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: Color(0xFF34FFA0),
              fontSize: 19,
              fontWeight: FontWeight.w900),
        ),
        if (d.teamMode)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('ALPHA ${d.teamRoundWins[0]} — ${d.teamRoundWins[1]} BRAVO',
                style: const TextStyle(
                    color: Color(0xFF38BDF8), fontWeight: FontWeight.w800)),
          ),
        const SizedBox(height: 10),
        for (var i = 0; i < standings.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(
                  width: 34,
                  child: Text(medals[i.clamp(0, 3)],
                      style: const TextStyle(fontSize: 16))),
              Expanded(
                child: Text(
                  '${standings[i].name}'
                  '${d.teamMode ? ' (${DuelMatch.teamLabel(standings[i].team)})' : ''}'
                  '${standings[i].id == _c.id ? ' — YOU' : ''}',
                  style: TextStyle(
                      color: standings[i].id == _c.id
                          ? const Color(0xFF34FFA0)
                          : Colors.white,
                      fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                '${standings[i].roundWins} wins • ${standings[i].kills} kills',
                style:
                    const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12),
              ),
            ]),
          ),
        const SizedBox(height: 12),
        if (_c.host != null)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFF4D2E),
              foregroundColor: Colors.white,
              minimumSize: const Size(240, 54),
            ),
            onPressed: _c.host!.rematch,
            icon: const Icon(Icons.replay),
            label: const Text('REMATCH — back to lobby',
                style: TextStyle(fontWeight: FontWeight.w900)),
          )
        else
          const Text('Waiting for the host to tap REMATCH…',
              style: TextStyle(color: Colors.white)),
      ]),
    );
  }

  Widget _calibrationCard() => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xE60B1220),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFF38BDF8), width: 2),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('🎯 CALIBRATE HEADING',
              style: TextStyle(
                  color: Color(0xFF38BDF8),
                  fontSize: 18,
                  fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          const Text(
            'Face your opponent / the arena centre, hold the phone steady, '
            'then tap CALIBRATE. Turning away from them will MISS.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 13),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0284C7),
                foregroundColor: Colors.white,
                minimumSize: const Size(200, 52)),
            onPressed: _calibrate,
            icon: const Icon(Icons.explore),
            label: const Text('CALIBRATE',
                style: TextStyle(fontWeight: FontWeight.w900)),
          ),
          TextButton(
            onPressed: () => setState(() {
              _calibrationDismissed = true;
              _feedback = 'Person-gated aim: FIRE only hits a detected player.';
            }),
            child: const Text('Skip — person-gated aim'),
          ),
        ]),
      );

  Widget _ringButton({
    required String label,
    required IconData icon,
    required Color color,
    required bool active,
    required double size,
    required VoidCallback onDown,
    required VoidCallback onUp,
  }) =>
      GestureDetector(
        onTapDown: (_) => onDown(),
        onTapUp: (_) => onUp(),
        onTapCancel: onUp,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: active ? 0.45 : 0.18),
            border: Border.all(color: color, width: active ? 4 : 2.5),
            boxShadow: [
              BoxShadow(
                  color: color.withValues(alpha: active ? 0.7 : 0.35),
                  blurRadius: active ? 22 : 10)
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: size * 0.3),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 15,
                      letterSpacing: 1.2)),
            ],
          ),
        ),
      );

  Widget _pill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xB30B1220),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color),
        ),
        child: Text(text,
            maxLines: 1,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w900)),
      );

  Widget _smallButton(
          IconData icon, String label, Color color, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 52,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xB30B1220),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: 0.8)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 18),
            Text(label,
                style: TextStyle(
                    color: color, fontSize: 9, fontWeight: FontWeight.w800)),
          ]),
        ),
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

/// Red arc around the crosshair pointing toward incoming damage:
/// 0 deg = ahead (top), +90 = right, 180 = behind (bottom).
class _HitDirectionPainter extends CustomPainter {
  _HitDirectionPainter({required this.directionDeg});
  final double directionDeg;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.32;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = Colors.redAccent.withValues(alpha: 0.9);
    // Canvas angle 0 = +x axis; ahead (up) is -90 deg.
    final mid = (directionDeg - 90) * math.pi / 180;
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius),
        mid - 0.45, 0.9, false, paint);
  }

  @override
  bool shouldRepaint(covariant _HitDirectionPainter old) =>
      old.directionDeg != directionDeg;
}

class _DuelOverlayPainter extends CustomPainter {
  _DuelOverlayPainter({
    required this.frame,
    required this.duel,
    required this.myId,
    required this.reticleColor,
    this.hitmarker = false,
    this.aimHeld = false,
  });
  final VisionFrame frame;
  final DuelMatch? duel;
  final int myId;
  final Color reticleColor;
  final bool hitmarker;
  final bool aimHeld;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final r = aimHeld ? 13.0 : 24.0; // AIM hold steadies/shrinks crosshair
    final reticle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = aimHeld ? 3 : 2
      ..color = reticleColor;
    canvas.drawCircle(Offset(cx, cy), r, reticle);
    canvas.drawLine(Offset(cx - r - 10, cy), Offset(cx + r + 10, cy), reticle);
    canvas.drawLine(Offset(cx, cy - r - 10), Offset(cx, cy + r + 10), reticle);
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

    // v8: outline detected persons so the player sees the gate working.
    for (final person in frame.persons) {
      final rect = Rect.fromLTRB(
        person.left * size.width,
        person.top * size.height,
        person.right * size.width,
        person.bottom * size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(10)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = const Color(0xFF34FFA0),
      );
      final tp = TextPainter(
        text: const TextSpan(
          text: 'PERSON',
          style: TextStyle(
            color: Color(0xFF34FFA0),
            fontSize: 10,
            fontWeight: FontWeight.w900,
            backgroundColor: Color(0xAA000000),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(rect.left, rect.top - 16));
    }

    final me = duel?.player(myId);
    for (final det in frame.markers) {
      if (det.id > 3) continue;
      final enemy = duel?.player(det.id);
      final isMe = det.id == myId;
      final isTeammate = !isMe &&
          duel?.teamMode == true &&
          me != null &&
          enemy != null &&
          enemy.team >= 0 &&
          enemy.team == me.team;
      final color = isMe
          ? const Color(0xFF38BDF8)
          : isTeammate
              ? const Color(0xFF4ADE80)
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
              'HP ${enemy?.hp ?? 100}${isTeammate ? ' TEAM' : ''}';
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
      old.frame != frame ||
      old.duel != duel ||
      old.myId != myId ||
      old.hitmarker != hitmarker ||
      old.aimHeld != aimHeld;
}
