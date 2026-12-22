import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/arena_calibration.dart';
import '../game/blaster.dart';
import '../game/camera_shot_validator.dart';
import '../game/cover.dart';
import '../game/duel.dart';
import '../game/game_mode.dart';
import '../game/weapon_controller.dart';
import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/registration.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import '../services/tracking_manager.dart';
import 'arena_calibration_screen.dart';
import 'registration_screen.dart';

/// Integrated Camera AR match screen (CameraX + AprilTag v3.4.2 JNI).
///
/// Supports full match lifecycle (Lobby/Setup -> Countdown -> Live Play ->
/// Results -> Rematch), blaster energy/reload, Level 1 visibility vs Level 2
/// registered cover occlusion, pause/safety check, and camera-free fallback.
class MarkerArScreen extends StatefulWidget {
  const MarkerArScreen({
    super.key,
    this.visionService,
    this.soundEngine,
    this.mode = GameMode.cameraArDuel,
    this.arenaConfig,
    this.registry,
  });

  final NativeVisionService? visionService;
  final SoundEngine? soundEngine;
  final GameMode mode;
  final SharedArenaConfig? arenaConfig;
  final RegistrationRegistry? registry;

  @override
  State<MarkerArScreen> createState() => _MarkerArScreenState();
}

class _MarkerArScreenState extends State<MarkerArScreen>
    with WidgetsBindingObserver {
  late final NativeVisionService _vision =
      widget.visionService ?? NativeVisionService();
  late final SoundEngine _sound = widget.soundEngine ?? SoundEngine();
  late final SharedArenaConfig _arena =
      widget.arenaConfig ?? SharedArenaConfig();
  late final RegistrationRegistry _registry =
      widget.registry ?? RegistrationRegistry();

  final Settings _prefs = Settings.current;
  late final WeaponController _weapon =
      WeaponController(initial: _prefs.blaster);
  bool _showUnknown = true;
  bool _paused = false;
  bool _ended = false;
  int _hits = 0;
  int _score = 0;
  int _alphaScore = 0;
  int _bravoScore = 0;
  int _blocked = 0;
  int _health = 100;
  final DuelState _duel = DuelState();
  int? _lastTargetId;
  int _shield = 25;
  int _timeLeft = 120;
  int _muzzleUntilMs = 0;
  int _tracerUntilMs = 0;
  int _lastTickMs = 0;
  String _feedback = 'Point rear camera at a tag36h11 marker (ID 0, 1, 10, 20)';
  Timer? _matchTimer;
  Timer? _fxTimer;

  BlasterType get _blaster => _weapon.blaster;
  int get _ammo => _weapon.ammo;
  bool get _reloading => _weapon.reloading;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timeLeft = widget.mode.defaultDurationSeconds;
    _lastTickMs = DateTime.now().millisecondsSinceEpoch;
    _sound.preload();
    if (widget.visionService == null) {
      final fps = _prefs.batterySaver ? 8 : _prefs.detectionFps;
      _vision.start(targetFps: fps);
      _sound.updateAmbient(active: true);
      _matchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _paused || _ended) return;
        setState(() {
          if (_timeLeft > 0) {
            _timeLeft--;
          } else {
            _ended = true;
            _sound.playVictory();
          }
        });
      });
      _fxTimer = Timer.periodic(const Duration(milliseconds: 60), (_) {
        if (!mounted || _paused || _ended) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        final dt = ((now - _lastTickMs) / 1000.0).clamp(0.0, 0.25);
        _lastTickMs = now;
        if (_weapon.tick(dt, now)) {
          _sound.playSfx('siege/select.wav', volume: 0.65);
          _feedback = '${_blaster.label} reloaded!';
        }
        if (_weapon.reloading ||
            now < _muzzleUntilMs ||
            now < _tracerUntilMs) {
          setState(() {});
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.visionService != null) return;
    if (state == AppLifecycleState.resumed) {
      if (!_paused && !_ended) {
        _vision.start();
        _sound.resumeLoops();
        _sound.updateAmbient(active: true);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _sound.pauseLoops();
      _vision.stop();
    }
  }

  @override
  void dispose() {
    _matchTimer?.cancel();
    _fxTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (widget.soundEngine == null) _sound.dispose();
    if (widget.visionService == null) {
      _vision.dispose();
    }
    super.dispose();
  }

  void _startReload() {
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
      setState(() =>
          _feedback = '${next.label} equipped ($_ammo/${next.magazineSize})');
    }
  }

  void _registerVisibleCover() {
    final frame = _vision.frameNotifier.value;
    DetectedMarker? coverTag;
    for (final m in frame.markers) {
      if (m.id == NativeVisionService.coverLeftTagId ||
          m.id == NativeVisionService.coverRightTagId ||
          m.id == NativeVisionService.arenaAnchorTagId) {
        coverTag = m;
        break;
      }
    }
    if (coverTag == null) {
      setState(() => _feedback = 'Show tag 20, 21 (cover) or 10 (anchor) first.');
      return;
    }
    if (coverTag.id == NativeVisionService.arenaAnchorTagId) {
      _arena.calibrateFromAnchor(
        anchorYawDeg: coverTag.yawDeg,
        anchorPitchDeg: coverTag.pitchDeg,
        anchorDistanceMeters: coverTag.distMeters,
        detectionMargin: coverTag.margin,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      setState(() {
        _feedback =
            'Arena origin calibrated on tag #10 (${(_arena.quality * 100).round()}% quality)';
      });
      _sound.playSfx('siege/ping.wav', volume: 0.7);
      return;
    }
    final progress = ((10.0 - coverTag.distMeters) / 7.0).clamp(0.15, 0.90);
    setState(() {
      _arena.obstacles
        ..removeWhere((c) => c.id == coverTag!.id)
        ..add(CoverObstacle(
          id: coverTag!.id,
          label: 'Tag ${coverTag.id} Cover',
          yawDegrees: coverTag.yawDeg,
          pitchDegrees: coverTag.pitchDeg,
          progress: progress,
          width: 0.75,
          height: 0.75,
          depth: 0.25,
        ));
      _feedback =
          'Registered cover tag #${coverTag.id} at ${coverTag.distMeters.toStringAsFixed(2)} m';
    });
    _sound.playSfx('siege/select.wav', volume: 0.6);
  }

  CameraShotResult _evaluateCurrentShot(int nowMs) {
    final frame = _vision.frameNotifier.value;
    return CameraShotValidator.evaluate(
      frame: frame,
      tracker: _vision.markerTracker,
      frameAgeMs: _vision.frameAgeMs(nowMs),
      trackingState: frame.markers.isNotEmpty
          ? _vision.trackingManager.state
          : null,
      registry: _registry,
      arenaObstacles: _arena.obstacles,
      personsAgeMs: _vision.personsAgeMs(nowMs),
      allowTaglessPerson: false,
    );
  }

  void _fireAtTarget() {
    if (_paused || _ended || _reloading) return;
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
    if (shot.ammoRemaining == 0) {
      _startReload();
    }

    final result = _evaluateCurrentShot(now);
    if (!result.isHit || result.targetId == null) {
      if (result.outcome == CameraShotOutcome.occludedByCover) {
        _sound.playImpact(armor: true);
        setState(() {
          _blocked++;
          _feedback =
              'OCCLUDED BY COVER in front of #${result.targetId ?? '?'}!';
        });
        return;
      }
      final msg = switch (result.outcome) {
        CameraShotOutcome.friendlyTarget =>
          'FRIENDLY — hold fire, teammate!',
        CameraShotOutcome.unregisteredTarget =>
          'IGNORED — unregistered or expired marker!',
        CameraShotOutcome.unrelatedPerson =>
          'MISS — unrelated person, aim at opponent marker!',
        CameraShotOutcome.staleTracking =>
          'TARGET LOST — Tracking unavailable (not cover).',
        CameraShotOutcome.notOpponent =>
          'MISS — aim directly at an opponent!',
        CameraShotOutcome.noTarget ||
        CameraShotOutcome.occludedByCover ||
        CameraShotOutcome.confirmedHit =>
          _vision.trackingManager.state == TrackingState.lost
              ? 'TARGET LOST — Tracking unavailable (not cover).'
              : 'MISS — aim directly inside a valid opponent tag/body.',
      };
      setState(() => _feedback = msg);
      return;
    }

    final targetId = result.targetId!;
    final headshot = result.headshot;
    final gunDamage = _blaster.duelDamageAt(
      headshot: headshot,
      distanceMeters: result.distanceMeters,
    );
    final killShot = _duel.isKillShot(
      targetId,
      headshot: headshot,
      damageOverride: gunDamage,
    );
    if (killShot) {
      _sound.playEnemyDeath();
    } else {
      _sound.playImpact(headshot: headshot);
    }
    if (_prefs.haptic) HapticFeedback.lightImpact();
    final damage = _duel.applyShot(
      targetId,
      headshot: headshot,
      damageOverride: gunDamage,
    );
    final pts = damage;
    setState(() {
      _hits++;
      _lastTargetId = targetId;
      _score += pts;
      if (targetId.isEven) {
        _bravoScore += pts;
      } else {
        _alphaScore += pts;
      }
      _feedback = killShot
          ? 'KILL! ${headshot ? 'HEADSHOT ' : ''}Player #$targetId down • Kills ${_duel.kills}'
          : '${headshot ? 'HEADSHOT' : 'HIT'} #$targetId -$damage HP • '
              'Opponent HP ${_duel.hpOf(targetId)}/100';
      final limit = widget.mode.defaultScoreLimit;
      if (widget.mode == GameMode.cameraArDuel && killShot) {
        _ended = true;
        _sound.playVictory();
      } else if (limit > 0 && _hits >= limit) {
        _ended = true;
        _sound.playVictory();
      }
    });
  }

  void _rematch() {
    _weapon.resetAll();
    _sound.playWaveStart();
    setState(() {
      _ended = false;
      _paused = false;
      _hits = 0;
      _score = 0;
      _alphaScore = 0;
      _bravoScore = 0;
      _blocked = 0;
      _health = 100;
      _duel.reset();
      _lastTargetId = null;
      _shield = 25;
      _timeLeft = widget.mode.defaultDurationSeconds;
      _feedback = 'Rematch ready!';
    });
  }

  Future<void> _openPauseMenu() async {
    setState(() => _paused = true);
    if (widget.visionService == null) await _vision.stop();
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Paused • Safety Check'),
        content: const Text(
          'Pause before repositioning. Only play with consenting participants in a clear area.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'register'),
            child: const Text('Register'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'calibrate'),
            child: const Text('Calibrate'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'quit'),
            child: const Text('Quit'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'resume'),
            child: const Text('Resume'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (action == 'quit') {
      Navigator.pop(context);
      return;
    }
    if (action == 'register') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => RegistrationScreen(registry: _registry),
        ),
      );
    } else if (action == 'calibrate') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ArenaCalibrationScreen(config: _arena),
        ),
      );
    }
    if (!mounted) return;
    setState(() => _paused = false);
    if (widget.visionService == null) await _vision.start();
  }

  @override
  Widget build(BuildContext context) {
    if (_ended) {
      return Scaffold(
        backgroundColor: const Color(0xFF070D18),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('MATCH COMPLETE',
                      style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF34FFA0))),
                  const SizedBox(height: 12),
                  Text('${widget.mode.label} • Score $_score • Hits $_hits'),
                  Text('ALPHA $_alphaScore  •  BRAVO $_bravoScore'),
                  Text('Cover blocks: $_blocked'),
                  Text('Kills ${_duel.kills} • Headshots ${_duel.headshots}'),
                  const SizedBox(height: 20),
                  FilledButton(
                      onPressed: _rematch, child: const Text('Rematch')),
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Home')),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF070D18),
      body: Stack(
        fit: StackFit.expand,
        children: [
          ValueListenableBuilder<int?>(
            valueListenable: _vision.textureIdNotifier,
            builder: (_, textureId, __) {
              if (textureId == null) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    const _VisionFallbackGrid(),
                    IgnorePointer(
                      child: ValueListenableBuilder<VisionFrame>(
                        valueListenable: _vision.frameNotifier,
                        builder: (_, frame, __) {
                          final now = DateTime.now().millisecondsSinceEpoch;
                          final shot = _evaluateCurrentShot(now);
                          return CustomPaint(
                            painter: _MarkerOverlayPainter(
                              frame: frame,
                              showUnknown: _showUnknown,
                              tracker: _vision.markerTracker,
                              reticleColor: shot.isHit
                                  ? const Color(0xFF34FFA0)
                                  : Color(_blaster.colorArgb),
                              blaster: _blaster,
                              muzzleActive: now < _muzzleUntilMs,
                              tracerActive: now < _tracerUntilMs,
                              recoilPx: _weapon.recoilPixels,
                              reloadProgress: _weapon.reloading
                                  ? _weapon.reloadProgress(now)
                                  : 0.0,
                              lockedId: shot.isHit ? shot.targetId : null,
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
                builder: (_, frame, ___) {
                  final now = DateTime.now().millisecondsSinceEpoch;
                  final shot = _evaluateCurrentShot(now);
                  return Center(
                    child: AspectRatio(
                      aspectRatio: frameDisplayAspect(frame),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Texture(textureId: textureId),
                          IgnorePointer(
                            child: CustomPaint(
                              painter: _MarkerOverlayPainter(
                                frame: frame,
                                showUnknown: _showUnknown,
                                tracker: _vision.markerTracker,
                                reticleColor: shot.isHit
                                    ? const Color(0xFF34FFA0)
                                    : Color(_blaster.colorArgb),
                                blaster: _blaster,
                                muzzleActive: now < _muzzleUntilMs,
                                tracerActive: now < _tracerUntilMs,
                                recoilPx: _weapon.recoilPixels,
                                reloadProgress: _weapon.reloading
                                    ? _weapon.reloadProgress(now)
                                    : 0.0,
                                lockedId: shot.isHit ? shot.targetId : null,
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
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          IconButton.filledTonal(
                            onPressed: _openPauseMenu,
                            icon: const Icon(Icons.pause, size: 18),
                          ),
                          _Badge(
                            text: '${_timeLeft ~/ 60}:${(_timeLeft % 60).toString().padLeft(2, '0')}',
                            color: Colors.white,
                          ),
                          _Badge(
                            text: 'HP $_health  SH $_shield',
                            color: const Color(0xFF4ADE80),
                          ),
                          _Badge(
                            text: 'A $_alphaScore : B $_bravoScore',
                            color: const Color(0xFFFACC15),
                          ),
                          _Badge(
                            text: _lastTargetId == null
                                ? 'OPP HP 100/100 • KILLS ${_duel.kills}'
                                : 'OPP #$_lastTargetId HP ${_duel.hpOf(_lastTargetId!)}/100 • KILLS ${_duel.kills}',
                            color: const Color(0xFFFF8A80),
                          ),
                          ValueListenableBuilder<TrackingState>(
                            valueListenable:
                                _vision.trackingManager.stateNotifier,
                            builder: (_, state, __) {
                              final color = switch (state) {
                                TrackingState.tracking =>
                                  const Color(0xFF34FFA0),
                                TrackingState.degraded =>
                                  const Color(0xFFFACC15),
                                TrackingState.lost => Colors.redAccent,
                                TrackingState.recovering =>
                                  const Color(0xFF38BDF8),
                              };
                              return _Badge(text: state.label, color: color);
                            },
                          ),
                          ValueListenableBuilder<VisionFrame>(
                            valueListenable: _vision.frameNotifier,
                            builder: (_, f, __) => _Badge(
                              text:
                                  '${f.fps.toStringAsFixed(0)} FPS • ${f.analysisMs.toStringAsFixed(0)} ms',
                              color: const Color(0xFF7DD3FC),
                            ),
                          ),
                          ValueListenableBuilder<int>(
                            valueListenable:
                                _vision.rejectedUnknownCountNotifier,
                            builder: (_, rej, __) => _Badge(
                              text: 'REJ $rej',
                              color: const Color(0xFFFF8A80),
                            ),
                          ),
                          FilterChip(
                            label: Text(_showUnknown ? 'Raw' : 'Reg',
                                style: const TextStyle(fontSize: 11)),
                            selected: _showUnknown,
                            onSelected: (v) => setState(() => _showUnknown = v),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ValueListenableBuilder<VisionStatus>(
                        valueListenable: _vision.statusNotifier,
                        builder: (_, status, __) {
                          if (status == VisionStatus.running) {
                            return const SizedBox.shrink();
                          }
                          return Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xD80B1220),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.amber),
                            ),
                            child: Text(
                              'Status: ${status.name} — ${_vision.errorMessageNotifier.value}',
                              style: const TextStyle(
                                  color: Colors.amber, fontSize: 12),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(
                        value: _ammo / _blaster.magazineSize,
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
                          '$_feedback   |   ${_blaster.label} ammo $_ammo/${_blaster.magazineSize}  Hits: $_hits  Blocked: $_blocked',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _registerVisibleCover,
                            icon: const Icon(Icons.shield, size: 16),
                            label: const Text('Register Cover'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _cycleWeapon,
                            icon: const Icon(Icons.swap_horiz, size: 16),
                            label: Text(_blaster.label),
                          ),
                          OutlinedButton.icon(
                            onPressed: _reloading ? null : _startReload,
                            icon: const Icon(Icons.bolt, size: 16),
                            label: Text(_reloading ? 'Reloading…' : 'Reload'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFFF4D2E),
                              foregroundColor: Colors.white,
                              minimumSize: const Size(110, 48),
                            ),
                            onPressed: _fireAtTarget,
                            icon: const Icon(Icons.gps_fixed),
                            label: const Text(
                              'FIRE',
                              style: TextStyle(fontWeight: FontWeight.w900),
                            ),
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
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xD80B1220),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _VisionFallbackGrid extends StatelessWidget {
  const _VisionFallbackGrid();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GridPainter(),
      child: const Center(
        child: Text(
          'CAMERA FALLBACK GRID\n(Grant camera permission on Android to run AprilTag detection)',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x2234FFA0)
      ..strokeWidth = 1;
    for (double x = 0; x <= size.width; x += 40) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 0; y <= size.height; y += 40) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _MarkerOverlayPainter extends CustomPainter {
  _MarkerOverlayPainter({
    required this.frame,
    required this.showUnknown,
    required this.tracker,
    required this.reticleColor,
    required this.blaster,
    this.muzzleActive = false,
    this.tracerActive = false,
    this.recoilPx = 0.0,
    this.reloadProgress = 0.0,
    this.lockedId,
  });

  final VisionFrame frame;
  final bool showUnknown;
  final MarkerTracker tracker;
  final Color reticleColor;
  final BlasterType blaster;
  final bool muzzleActive;
  final bool tracerActive;
  final double recoilPx;
  final double reloadProgress;
  final int? lockedId;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5 - recoilPx * 0.5;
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
          Offset(size.width * 0.58, size.height * 0.92),
          Offset(cx + spread, cy + spread * 0.25),
          tp,
        );
      }
    }
    if (muzzleActive) {
      canvas.drawCircle(
        Offset(cx, cy),
        24 + blaster.recoilKick * 0.45,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..color = Color(blaster.colorArgb).withValues(alpha: 0.75),
      );
    }
    if (reloadProgress > 0.0) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: 28),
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
    final reticlePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = lockedId != null ? 3 : 2
      ..color = reticleColor;
    canvas.drawCircle(Offset(cx, cy), 18, reticlePaint);
    canvas.drawLine(Offset(cx - 28, cy), Offset(cx + 28, cy), reticlePaint);
    canvas.drawLine(Offset(cx, cy - 28), Offset(cx, cy + 28), reticlePaint);
    canvas.drawCircle(Offset(cx, cy), 2.5, Paint()..color = reticleColor);

    for (final det in frame.markers) {
      if (!det.registered && !showUnknown) continue;
      final reg = tracker.activeTarget(det.id);
      final isLocked = lockedId == det.id;
      final Color color = !det.registered
          ? Colors.redAccent
          : switch (reg?.role) {
              MarkerRole.player =>
                isLocked ? const Color(0xFF34FFA0) : const Color(0xFF22D3EE),
              MarkerRole.cover => const Color(0xFFFACC15),
              MarkerRole.anchor => const Color(0xFF38BDF8),
              null => Colors.redAccent,
            };

      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isLocked ? 4.0 : (det.registered ? 3.0 : 1.5)
        ..color = color;

      final pts = markerDisplayQuad(det, frame.rotationDeg);
      if (pts.length == 4) {
        final path = Path()
          ..moveTo(pts[0].$1 * size.width, pts[0].$2 * size.height)
          ..lineTo(pts[1].$1 * size.width, pts[1].$2 * size.height)
          ..lineTo(pts[2].$1 * size.width, pts[2].$2 * size.height)
          ..lineTo(pts[3].$1 * size.width, pts[3].$2 * size.height)
          ..close();
        canvas.drawPath(path, outline);
      }

      final (tx, ty) =
          transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);
      final tp = TextPainter(
        text: TextSpan(
          text: det.registered
              ? (isLocked
                  ? 'LOCKED #${det.id} ${det.distMeters.toStringAsFixed(1)}m'
                  : '#${det.id} ${det.distMeters.toStringAsFixed(1)}m')
              : '#${det.id} UNK',
          style: TextStyle(
            color: color,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            backgroundColor: const Color(0xAA000000),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(tx * size.width - tp.width / 2, ty * size.height - tp.height - 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerOverlayPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.showUnknown != showUnknown ||
      oldDelegate.reticleColor != reticleColor ||
      oldDelegate.blaster != blaster ||
      oldDelegate.muzzleActive != muzzleActive ||
      oldDelegate.tracerActive != tracerActive ||
      oldDelegate.recoilPx != recoilPx ||
      oldDelegate.reloadProgress != reloadProgress ||
      oldDelegate.lockedId != lockedId;
}
