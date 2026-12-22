import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/aim_math.dart';
import '../game/blaster.dart';
import '../game/camera_shot_validator.dart';
import '../game/duel.dart';
import '../game/heading_targeting.dart';
import '../game/person_gate.dart';
import '../game/weapon_controller.dart';
import '../network/client.dart';
import '../services/aim_service.dart';
import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';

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
  const DuelArenaScreen({
    super.key,
    required this.client,
    this.visionService,
    this.soundEngine,
  });
  final Client client;
  final NativeVisionService? visionService;
  final SoundEngine? soundEngine;

  @override
  State<DuelArenaScreen> createState() => _DuelArenaScreenState();
}

class _DuelArenaScreenState extends State<DuelArenaScreen>
    with SingleTickerProviderStateMixin {
  late final NativeVisionService _vision =
      widget.visionService ?? NativeVisionService();
  late final SoundEngine _sound = widget.soundEngine ?? SoundEngine();
  final Settings _prefs = Settings.current;
  late final WeaponController _weapon =
      WeaponController(initial: _prefs.blaster);
  late final AimService _aim =
      AimService(sensitivity: _prefs.sensitivity, invert: _prefs.invert);
  late final AnimationController _hurt = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650));
  void Function()? _prevChanged;
  bool _aimHeld = false;
  bool _fireHeld = false;
  bool _calibrated = false;
  bool _calibrationDismissed = false;
  int _lastEventSeq = -1;
  int _lastMissSeq = 0;
  String _feedback = 'Face your opponent, tap CALIBRATE, then FIRE!';
  final List<String> _killFeed = [];
  int _lastTargetId = -1;
  int _lastRound = 1;
  bool _matchSoundPlayed = false;
  int _hitmarkerUntilMs = 0;
  int _tracerUntilMs = 0;
  int _muzzleUntilMs = 0;
  int _hitDirUntilMs = 0;
  double _hitDirDeg = 0;
  double _prevAimDeg = 0;
  Timer? _tickTimer;
  Timer? _fireTimer;
  int _lastTickMs = 0;
  // v8/v10 person-detection smoothing: tightened to 200 ms so quick camera
  // flicks off a player onto empty air/walls never hit a stale ghost box.
  static const int _personGraceMs = 200;
  List<PersonBox> _lastPersons = const [];
  int _lastPersonMs = 0;
  int _lastPersonSourceTs = 0;
  void Function()? _frameListener;

  Client get _c => widget.client;
  DuelMatch? get _duel => _c.duel;
  DuelPlayerState? get _me => _duel?.player(_c.id);
  BlasterType get _blaster => _weapon.blaster;
  int get _ammo => _weapon.ammo;
  bool get _reloading => _weapon.reloading;

  @override
  void initState() {
    super.initState();
    _prevChanged = _c.changed;
    _c.changed = () {
      _prevChanged?.call();
      _onDuelUpdate();
    };
    _aim.select(_prefs.mode);
    _aim.resume();
    _prevAimDeg = _aim.myAngle;
    _lastTickMs = DateTime.now().millisecondsSinceEpoch;
    _sound.preload();
    if (widget.visionService == null) {
      _sound.updateAmbient(active: true);
      _vision.start(
          targetFps: _prefs.batterySaver ? 8 : _prefs.detectionFps);
    }
    _frameListener = () {
      final frame = _vision.frameNotifier.value;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (frame.personsTimestampMs > 0) {
        if (frame.personsTimestampMs != _lastPersonSourceTs) {
          _lastPersonSourceTs = frame.personsTimestampMs;
          if (frame.persons.isNotEmpty) {
            _lastPersons = frame.persons;
            _lastPersonMs = now;
          } else {
            _lastPersons = const [];
            _lastPersonMs = 0;
          }
        }
      } else if (frame.persons.isNotEmpty) {
        _lastPersons = frame.persons;
        _lastPersonMs = now;
      } else {
        _lastPersons = const [];
        _lastPersonMs = 0;
      }
    };
    _vision.frameNotifier.addListener(_frameListener!);
    // Heading broadcast + reload/recoil tick + footstep cadence.
    _tickTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final dt = ((now - _lastTickMs) / 1000.0).clamp(0.0, 0.25);
      _lastTickMs = now;
      _aim.sensitivity = _prefs.sensitivity;
      final deltaDeg = normalizeAngleDiff(_aim.myAngle, _prevAimDeg);
      _prevAimDeg = _aim.myAngle;
      if (_canFight) _sound.accumulateAimMovement(deltaDeg, now);
      if (_weapon.tick(dt, now)) {
        _sound.playSfx('siege/select.wav', volume: 0.65);
        _feedback = '${_blaster.label} reloaded — FIGHT!';
      }
      if (now % 240 < 60) {
        _c.sendHeading(_aim.myAngle, calibrated: _calibrated);
      }
      setState(() {});
    });
    _onDuelUpdate(initial: true);
  }

  @override
  void dispose() {
    _c.changed = _prevChanged;
    _tickTimer?.cancel();
    _fireTimer?.cancel();
    if (_frameListener != null) {
      _vision.frameNotifier.removeListener(_frameListener!);
    }
    _hurt.dispose();
    _aim.dispose();
    if (widget.soundEngine == null) _sound.dispose();
    if (widget.visionService == null) _vision.dispose();
    super.dispose();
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
        if (d.lastEliminated) {
          _sound.playPlayerDeath();
        } else {
          _sound.playPlayerHurt();
        }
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
        if (d.lastEliminated) {
          _sound.playEnemyDeath();
        } else {
          _sound.playImpact(headshot: d.lastHeadshot);
        }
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
      _weapon.resetAll();
      _fireHeld = false;
      _aimHeld = false;
      _fireTimer?.cancel();
      _sound.playWaveStart();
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
          if (iWon) {
            _sound.playVictory();
          } else {
            _sound.playDefeat();
          }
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
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_weapon.startReload(now)) {
      _sound.playWeaponReload(_blaster);
      setState(() => _feedback = 'Reloading ${_blaster.label}…');
    }
  }

  void _cycleWeapon() {
    final values = BlasterType.values;
    final next = values[(_blaster.index + 1) % values.length];
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_weapon.switchWeapon(next, now)) {
      _prefs.blaster = next;
      _prefs.save();
      _sound.playWeaponSwitch();
      setState(() => _feedback = '${next.label} equipped (${_weapon.ammo}/${next.magazineSize})');
    }
  }

  /// Persons visible now, with tight 200 ms grace over one dropped ML Kit frame.
  (List<PersonBox>, int?) _personsNow(int nowMs) {
    final frame = _vision.frameNotifier.value;
    if (frame.persons.isNotEmpty) {
      final age = _vision.personsAgeMs(nowMs) ??
          (_lastPersonMs > 0 ? nowMs - _lastPersonMs : 0);
      return (frame.persons, age);
    }
    if (_lastPersonMs > 0 && nowMs - _lastPersonMs <= _personGraceMs) {
      return (_lastPersons, nowMs - _lastPersonMs);
    }
    return (const <PersonBox>[], null);
  }

  /// Evaluates the current camera crosshair using strict hitbox, identity,
  /// freshness, heading-cone, and cover-occlusion checks.
  CameraShotResult _evaluateCurrentShot(int nowMs) {
    final d = _duel;
    final me = _me;
    if (d == null || me == null) {
      return const CameraShotResult(outcome: CameraShotOutcome.noTarget);
    }
    final frame = _vision.frameNotifier.value;
    final (persons, personsAgeMs) = _personsNow(nowMs);
    final fallbackId = pickFallbackTarget(d, _c.id, _lastTargetId);
    HeadingShotResult? verdict;
    if (fallbackId != null) {
      final victim = d.player(fallbackId)!;
      final ids = d.players.keys.toList()..sort();
      final bearing = relativeBearingDeg(
          ids.indexOf(_c.id), ids.indexOf(victim.id), ids.length);
      verdict = evaluateHeadingShot(
        aimHeadingDeg: _aim.myAngle,
        targetDirectionDeg: bearing,
        coneDeg: defaultConeDeg +
            _blaster.hitBonusDegrees +
            (_aimHeld ? 8 : 0),
        calibrated: _calibrated,
        sampleAgeMs: _aim.headingAgeMs(nowMs),
      );
    }
    return CameraShotValidator.evaluate(
      frame: frame,
      tracker: _vision.markerTracker,
      frameAgeMs: _vision.frameAgeMs(nowMs),
      trackingState: frame.markers.isNotEmpty
          ? _vision.trackingManager.state
          : null,
      duel: d,
      shooterId: _c.id,
      shooterTeam: me.team,
      personsOverride: persons,
      personsAgeMs: personsAgeMs,
      heading: verdict,
      allowTaglessPerson: true,
      fallbackTargetId: fallbackId,
      maxPersonAgeMs: _personGraceMs,
    );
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
    final shot = _weapon.tryFire(now);
    if (shot.outcome == WeaponFireOutcome.empty) {
      _sound.playEmptyClick();
      if (shot.autoReloadStarted) {
        _sound.playWeaponReload(shot.blaster);
        setState(() => _feedback = 'Reloading ${shot.blaster.label}…');
      }
      return;
    }
    if (!shot.didFire) return;

    _sound.playWeaponFire(shot.blaster);
    _muzzleUntilMs = now + (shot.blaster.muzzleDuration * 1000).round();
    _tracerUntilMs = now + (shot.blaster == BlasterType.sniper ? 220 : 120);
    if (_prefs.haptic) HapticFeedback.lightImpact();
    if (shot.ammoRemaining == 0) {
      _startReload(auto: true);
    }

    final result = _evaluateCurrentShot(now);
    if (!result.isHit || result.targetId == null) {
      if (result.outcome == CameraShotOutcome.occludedByCover) {
        _sound.playImpact(armor: true);
      }
      final msg = switch (result.outcome) {
        CameraShotOutcome.occludedByCover =>
          'BLOCKED BY COVER — ${result.targetId != null ? _nameOf(result.targetId!) : 'target'} is hidden!',
        CameraShotOutcome.friendlyTarget =>
          'FRIENDLY — hold fire, teammate!',
        CameraShotOutcome.unregisteredTarget =>
          'IGNORED — unregistered marker/object!',
        CameraShotOutcome.unrelatedPerson =>
          'MISS — unrelated person, not your opponent!',
        CameraShotOutcome.notOpponent =>
          'NOT YOUR OPPONENT — turn toward ${result.targetId != null ? _nameOf(result.targetId!) : 'target'}!',
        CameraShotOutcome.staleTracking =>
          'TRACKING STALE — hold steady on target!',
        CameraShotOutcome.noTarget || CameraShotOutcome.confirmedHit =>
          'NO TARGET — aim directly at the opponent!',
      };
      setState(() => _feedback = msg);
      return;
    }

    final targetId = result.targetId!;
    final victim = d.player(targetId);
    if (victim == null || !victim.alive) {
      setState(() => _feedback = 'NO TARGET — no alive opponent.');
      return;
    }
    final headshot = result.headshot;
    final damage = _blaster.duelDamageAt(
      headshot: headshot,
      distanceMeters: result.distanceMeters,
    );
    _lastTargetId = targetId;
    _hitmarkerUntilMs = now + 350;
    setState(() => _feedback =
        '${headshot ? 'HEADSHOT' : 'HIT'} ${victim.name} '
        '-$damage HP (${math.max(0, victim.hp - damage)}/100)');
    _c.duelHit(
      targetId,
      headshot: headshot,
      headingDeg: _aim.myAngle,
      calibrated: _calibrated,
      blasterIndex: _blaster.index,
      distanceMeters: result.distanceMeters,
      aimHeld: _aimHeld,
      markerLock: result.markerLock,
    );
  }

  bool get _canFight =>
      _duel?.phase == DuelPhase.fighting && (_me?.alive ?? false);

  /// Honest target indicator driven by the exact same [CameraShotValidator]
  /// used by [_fire], so lock state always matches real hit eligibility.
  (String, Color, bool) _lockInfo() {
    final d = _duel;
    final me = _me;
    if (d == null || me == null || d.phase != DuelPhase.fighting) {
      return ('', Colors.white, false);
    }
    if (!me.alive) return ('ELIMINATED — spectating', Colors.redAccent, false);
    final now = DateTime.now().millisecondsSinceEpoch;
    final result = _evaluateCurrentShot(now);
    final frame = _vision.frameNotifier.value;
    return switch (result.outcome) {
      CameraShotOutcome.confirmedHit => (
          result.headshot
              ? 'HEADSHOT ZONE: ${_nameOf(result.targetId!)}'
              : 'LOCKED: ${_nameOf(result.targetId!)}',
          result.headshot
              ? const Color(0xFFFF4D2E)
              : const Color(0xFF34FFA0),
          true,
        ),
      CameraShotOutcome.occludedByCover => (
          'COVER BLOCKED',
          const Color(0xFFFACC15),
          false,
        ),
      CameraShotOutcome.friendlyTarget => (
          'FRIENDLY — hold fire',
          const Color(0xFF4ADE80),
          false,
        ),
      CameraShotOutcome.unregisteredTarget => (
          'UNKNOWN TAG — ignored',
          const Color(0xFF94A3B8),
          false,
        ),
      CameraShotOutcome.unrelatedPerson => (
          'UNRELATED PERSON — aim at opponent',
          const Color(0xFFFACC15),
          false,
        ),
      CameraShotOutcome.notOpponent => (
          'PERSON SEEN — not ${result.targetId != null ? _nameOf(result.targetId!) : 'opponent'}, turn toward them',
          const Color(0xFFFACC15),
          false,
        ),
      CameraShotOutcome.staleTracking => (
          'TRACKING STALE — hold steady',
          const Color(0xFFFACC15),
          false,
        ),
      CameraShotOutcome.noTarget => (
          frame.personDetectionAvailable || frame.markers.isNotEmpty
              ? 'NO TARGET — aim at the player'
              : 'NO TARGET — person detection unavailable',
          const Color(0xFF94A3B8),
          false,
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
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(
                          color: Color(0xFF0B1220),
                          child: Center(
                            child: Text(
                              'CAMERA PREVIEW\nGrant camera permission to target enemy tags',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Color(0xFF94A3B8)),
                            ),
                          ),
                        ),
                        IgnorePointer(
                          child: ValueListenableBuilder<VisionFrame>(
                            valueListenable: _vision.frameNotifier,
                            builder: (_, frame, __) {
                              final lock = _lockInfo();
                              return CustomPaint(
                                painter: _DuelOverlayPainter(
                                  frame: frame,
                                  duel: d,
                                  myId: _c.id,
                                  tracker: _vision.markerTracker,
                                  reticleColor: lock.$3
                                      ? lock.$2
                                      : Color(_blaster.colorArgb),
                                  lockedMarkerId: lock.$3
                                      ? _evaluateCurrentShot(nowMs).targetId
                                      : null,
                                  hitmarker: nowMs < _hitmarkerUntilMs,
                                  muzzleActive: nowMs < _muzzleUntilMs,
                                  tracerActive: nowMs < _tracerUntilMs,
                                  blaster: _blaster,
                                  recoilPx: _weapon.recoilPixels,
                                  reloadProgress: _weapon.reloading
                                      ? _weapon.reloadProgress(nowMs)
                                      : 0.0,
                                  aimHeld: _aimHeld,
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  }
                  return ValueListenableBuilder<VisionFrame>(
                    valueListenable: _vision.frameNotifier,
                    builder: (_, frame, __) {
                      final lock = _lockInfo();
                      final shot = _evaluateCurrentShot(nowMs);
                      return Center(
                        child: AspectRatio(
                          aspectRatio: frameDisplayAspect(frame),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Texture(textureId: textureId),
                              IgnorePointer(
                                child: CustomPaint(
                                  painter: _DuelOverlayPainter(
                                    frame: frame,
                                    duel: d,
                                    myId: _c.id,
                                    tracker: _vision.markerTracker,
                                    reticleColor: lock.$3
                                        ? lock.$2
                                        : Color(_blaster.colorArgb),
                                    lockedMarkerId:
                                        lock.$3 ? shot.targetId : null,
                                    hitmarker: nowMs < _hitmarkerUntilMs,
                                    muzzleActive: nowMs < _muzzleUntilMs,
                                    tracerActive: nowMs < _tracerUntilMs,
                                    blaster: _blaster,
                                    recoilPx: _weapon.recoilPixels,
                                    reloadProgress: _weapon.reloading
                                        ? _weapon.reloadProgress(nowMs)
                                        : 0.0,
                                    aimHeld: _aimHeld,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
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
                    bottom: 140,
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
                            _smallButton(Icons.swap_horiz, _blaster.label,
                                Color(_blaster.colorArgb), _cycleWeapon),
                            const SizedBox(height: 5),
                            _smallButton(Icons.refresh, 'Reload',
                                const Color(0xFF4ADE80), _startReload),
                            const SizedBox(height: 5),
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
          width: 56,
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xB30B1220),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.8)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: color, size: 16),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
    required this.tracker,
    required this.reticleColor,
    required this.blaster,
    this.lockedMarkerId,
    this.hitmarker = false,
    this.muzzleActive = false,
    this.tracerActive = false,
    this.recoilPx = 0.0,
    this.reloadProgress = 0.0,
    this.aimHeld = false,
  });
  final VisionFrame frame;
  final DuelMatch? duel;
  final int myId;
  final MarkerTracker tracker;
  final Color reticleColor;
  final BlasterType blaster;
  final int? lockedMarkerId;
  final bool hitmarker;
  final bool muzzleActive;
  final bool tracerActive;
  final double recoilPx;
  final double reloadProgress;
  final bool aimHeld;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5 - recoilPx * 0.5;
    final r = aimHeld ? 13.0 : 22.0; // AIM hold steadies/shrinks crosshair
    if (tracerActive) {
      final tp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = blaster.tracerWidth
        ..color = Color(blaster.colorArgb).withValues(alpha: 0.85);
      final pellets = blaster.pelletCount;
      for (int i = 0; i < pellets; i++) {
        final spread = pellets == 1 ? 0.0 : ((i / (pellets - 1)) - 0.5) * 44.0;
        canvas.drawLine(
          Offset(size.width * 0.58, size.height * 0.94),
          Offset(cx + spread, cy + spread * 0.25),
          tp,
        );
      }
    }
    if (muzzleActive) {
      canvas.drawCircle(
        Offset(cx, cy),
        r + 8 + blaster.recoilKick * 0.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..color = Color(blaster.colorArgb).withValues(alpha: 0.75),
      );
    }
    if (reloadProgress > 0.0) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: r + 10),
        -math.pi / 2,
        reloadProgress * math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFACC15),
      );
    }
    final reticle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = aimHeld ? 3 : 2
      ..color = reticleColor;
    canvas.drawCircle(Offset(cx, cy), r, reticle);
    canvas.drawLine(Offset(cx - r - 10, cy), Offset(cx + r + 10, cy), reticle);
    canvas.drawLine(Offset(cx, cy - r - 10), Offset(cx, cy + r + 10), reticle);
    canvas.drawCircle(
      Offset(cx, cy),
      2.5,
      Paint()..color = reticleColor,
    );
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

    // Draw detected person silhouettes / exact segment capsules so players
    // see the true hittable body area (no phantom hits in empty air).
    for (final person in frame.persons) {
      if (!person.isValid) continue;
      final hitNow = person.containsCrosshair();
      final boxColor = hitNow
          ? (person.crosshairOnHead
              ? const Color(0xFFFF4D2E)
              : const Color(0xFF34FFA0))
          : const Color(0x8838BDF8);
      if (person.segments.isNotEmpty) {
        for (final seg in person.segments) {
          final p1 = Offset(seg.x1 * size.width, seg.y1 * size.height);
          final p2 = Offset(seg.x2 * size.width, seg.y2 * size.height);
          final strokeW =
              (seg.radius * 2 * math.min(size.width, size.height)).clamp(6.0, 96.0);
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = strokeW
              ..color = boxColor.withValues(alpha: hitNow ? 0.28 : 0.16),
          );
        }
      }
      final rect = Rect.fromLTRB(
        person.left * size.width,
        person.top * size.height,
        person.right * size.width,
        person.bottom * size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(8)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = hitNow ? 2.5 : 1.5
          ..color = boxColor,
      );
      if (person.headX >= 0 && person.headY >= 0) {
        final headR = (person.height * 0.14).clamp(0.035, 0.085) *
            math.min(size.width, size.height);
        canvas.drawCircle(
          Offset(person.headX * size.width, person.headY * size.height),
          headR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = person.crosshairOnHead
                ? const Color(0xFFFF4D2E)
                : boxColor.withValues(alpha: 0.7),
        );
      }
      final tp = TextPainter(
        text: TextSpan(
          text: hitNow
              ? (person.crosshairOnHead ? 'HEAD' : 'BODY')
              : 'PERSON',
          style: TextStyle(
            color: boxColor,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            backgroundColor: const Color(0xAA000000),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(rect.left, rect.top - 16));
    }

    final me = duel?.player(myId);
    for (final det in frame.markers) {
      final reg = tracker.activeTarget(det.id);
      if (reg != null && reg.role == MarkerRole.cover) {
        final quad = markerDisplayQuad(det, frame.rotationDeg);
        if (quad.length == 4) {
          final path = Path()
            ..moveTo(quad[0].$1 * size.width, quad[0].$2 * size.height)
            ..lineTo(quad[1].$1 * size.width, quad[1].$2 * size.height)
            ..lineTo(quad[2].$1 * size.width, quad[2].$2 * size.height)
            ..lineTo(quad[3].$1 * size.width, quad[3].$2 * size.height)
            ..close();
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = const Color(0xFFFACC15),
          );
        }
        continue;
      }
      if (det.id > 3) continue;
      final enemy = duel?.player(det.id);
      final isMe = det.id == myId;
      final isTeammate = !isMe &&
          duel?.teamMode == true &&
          me != null &&
          enemy != null &&
          enemy.team >= 0 &&
          enemy.team == me.team;
      final isLocked = lockedMarkerId == det.id;
      final color = isMe
          ? const Color(0xFF38BDF8)
          : isTeammate
              ? const Color(0xFF4ADE80)
              : isLocked
                  ? const Color(0xFF34FFA0)
                  : (enemy?.alive ?? true)
                      ? Colors.redAccent
                      : const Color(0xFF94A3B8);
      final (tx, ty) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final center = Offset(tx * size.width, ty * size.height);
      final quad = markerDisplayQuad(det, frame.rotationDeg);
      if (quad.length == 4) {
        final path = Path()
          ..moveTo(quad[0].$1 * size.width, quad[0].$2 * size.height)
          ..lineTo(quad[1].$1 * size.width, quad[1].$2 * size.height)
          ..lineTo(quad[2].$1 * size.width, quad[2].$2 * size.height)
          ..lineTo(quad[3].$1 * size.width, quad[3].$2 * size.height)
          ..close();
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isLocked ? 3.5 : 2.5
            ..color = color,
        );
      } else {
        canvas.drawCircle(
            center,
            18,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5
              ..color = color);
      }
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
      tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - 46));
      if (!isMe && enemy != null) {
        const w = 76.0;
        final left = center.dx - w / 2;
        final top = center.dy - 30;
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
      old.reticleColor != reticleColor ||
      old.blaster != blaster ||
      old.lockedMarkerId != lockedMarkerId ||
      old.hitmarker != hitmarker ||
      old.muzzleActive != muzzleActive ||
      old.tracerActive != tracerActive ||
      old.recoilPx != recoilPx ||
      old.reloadProgress != reloadProgress ||
      old.aimHeld != aimHeld;
}
