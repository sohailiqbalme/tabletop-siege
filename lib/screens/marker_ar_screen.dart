import 'dart:math' as math;

import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../game/cover.dart';
import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/settings.dart';
import '../services/tracking_manager.dart';

/// Live CameraX + native AprilTag AR prototype & marker diagnostics screen.
///
/// Renders native camera output via Flutter [Texture] (zero raw frame copies
/// over Platform Channels), draws live tag outlines/poses, rejects unknown tags,
/// and supports registering physical anchor/cover tags for occlusion testing.
class MarkerArScreen extends StatefulWidget {
  const MarkerArScreen({super.key, this.visionService});
  final NativeVisionService? visionService;

  @override
  State<MarkerArScreen> createState() => _MarkerArScreenState();
}

class _MarkerArScreenState extends State<MarkerArScreen>
    with WidgetsBindingObserver {
  late final NativeVisionService _vision =
      widget.visionService ?? NativeVisionService();
  bool _showUnknown = true;
  bool _coverRegistered = false;
  int _hits = 0;
  int _blocked = 0;
  String _feedback = 'Point rear camera at a tag36h11 marker (ID 0, 1, 10, 20)';
  final List<CoverObstacle> _registeredCover = <CoverObstacle>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.visionService == null) {
      _vision.start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.visionService != null) return;
    if (state == AppLifecycleState.resumed) {
      _vision.start();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _vision.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.visionService == null) {
      _vision.dispose();
    }
    super.dispose();
  }

  Future<void> _sfx(String name, {double volume = 0.75}) async {
    if (!Settings.current.sound) return;
    try {
      await FlameAudio.play(name, volume: volume);
    } on Object {
      // Ignore audio failures in headless/test runs.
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
    final progress = ((10.0 - coverTag.distMeters) / 7.0).clamp(0.15, 0.90);
    setState(() {
      _registeredCover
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
      _coverRegistered = true;
      _feedback =
          'Registered cover tag #${coverTag.id} at ${coverTag.distMeters.toStringAsFixed(2)} m';
    });
    _sfx('siege/select.wav', volume: 0.6);
  }

  void _fireAtTarget() {
    _sfx('fire.wav', volume: 0.85);
    final frame = _vision.frameNotifier.value;
    final tracker = _vision.markerTracker;
    DetectedMarker? target;
    double bestCenterDist = double.infinity;

    for (final det in frame.markers) {
      final reg = tracker.activeTarget(det.id);
      if (reg == null || reg.role != MarkerRole.player) continue;
      final dx = det.cx - 0.5;
      final dy = det.cy - 0.5;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < 0.22 && d < bestCenterDist) {
        bestCenterDist = d;
        target = det;
      }
    }

    if (target == null) {
      setState(() => _feedback = 'No registered player tag (ID 0 or 1) in reticle.');
      return;
    }

    // Check whether a visible/registered cover tag sits closer along the line of sight.
    bool occluded = false;
    for (final det in frame.markers) {
      final reg = tracker.activeTarget(det.id);
      if (reg == null || reg.role != MarkerRole.cover) continue;
      final sameLine = (det.yawDeg - target.yawDeg).abs() < 14.0 &&
          (det.pitchDeg - target.pitchDeg).abs() < 14.0;
      if (sameLine && det.distMeters > 0 && det.distMeters < target.distMeters) {
        occluded = true;
        break;
      }
    }

    if (occluded) {
      _sfx('siege/armor.wav', volume: 0.75);
      setState(() {
        _blocked++;
        _feedback = 'BLOCKED by cover tag in front of #${target!.id}!';
      });
      return;
    }

    _sfx('hit.wav', volume: 0.85);
    if (Settings.current.haptic) {
      HapticFeedback.lightImpact();
    }
    setState(() {
      _hits++;
      _feedback =
          'HIT player tag #${target!.id} (${target.distMeters.toStringAsFixed(2)} m)!';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF070D18),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Layer 1: Native CameraX Texture (or clean fallback when unavailable).
          ValueListenableBuilder<int?>(
            valueListenable: _vision.textureIdNotifier,
            builder: (_, textureId, __) {
              if (textureId == null) {
                return const _VisionFallbackGrid();
              }
              return ValueListenableBuilder<VisionFrame>(
                valueListenable: _vision.frameNotifier,
                builder: (_, frame, ___) {
                  final rot = frame.rotationDeg;
                  final aspect = (rot == 90 || rot == 270)
                      ? frame.frameHeight / math.max(1, frame.frameWidth)
                      : frame.frameWidth / math.max(1, frame.frameHeight);
                  return Center(
                    child: AspectRatio(
                      aspectRatio: aspect.clamp(0.4, 2.5),
                      child: Texture(textureId: textureId),
                    ),
                  );
                },
              );
            },
          ),

          // Layer 2: Live AprilTag quads, poses, and center aiming reticle.
          IgnorePointer(
            child: ValueListenableBuilder<VisionFrame>(
              valueListenable: _vision.frameNotifier,
              builder: (_, frame, __) => CustomPaint(
                painter: _MarkerOverlayPainter(
                  frame: frame,
                  showUnknown: _showUnknown,
                  tracker: _vision.markerTracker,
                ),
              ),
            ),
          ),

          // Layer 3: Compact top telemetry strip + bottom action bar.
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
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.arrow_back, size: 18),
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
                                  '${f.fps.toStringAsFixed(0)} FPS • ${f.analysisMs.toStringAsFixed(0)} ms • ${f.frameWidth}×${f.frameHeight}',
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
                            label: Text(_showUnknown ? 'Raw tags' : 'Reg only',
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
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xCC0B1220),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '$_feedback   |   Hits: $_hits  Blocked: $_blocked${_coverRegistered ? "  Cover: ${_registeredCover.length}" : ""}',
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
                            onPressed: () {
                              _vision.trackingManager.reset();
                              setState(() {
                                _registeredCover.clear();
                                _coverRegistered = false;
                                _feedback = 'Tracking reset & cover cleared.';
                              });
                            },
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Reset'),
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
  });

  final VisionFrame frame;
  final bool showUnknown;
  final MarkerTracker tracker;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final reticlePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xCC34FFA0);
    canvas.drawCircle(Offset(cx, cy), 22, reticlePaint);
    canvas.drawLine(Offset(cx - 32, cy), Offset(cx + 32, cy), reticlePaint);
    canvas.drawLine(Offset(cx, cy - 32), Offset(cx, cy + 32), reticlePaint);

    for (final det in frame.markers) {
      if (!det.registered && !showUnknown) continue;
      final reg = tracker.activeTarget(det.id);
      final Color color = !det.registered
          ? Colors.redAccent
          : switch (reg?.role) {
              MarkerRole.player => const Color(0xFF34FFA0),
              MarkerRole.cover => const Color(0xFFFACC15),
              MarkerRole.anchor => const Color(0xFF38BDF8),
              null => Colors.redAccent,
            };

      final outline = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = det.registered ? 3.0 : 1.5
        ..color = color;

      if (det.corners.length == 8) {
        final path = Path()
          ..moveTo(det.corners[0] * size.width, det.corners[1] * size.height)
          ..lineTo(det.corners[2] * size.width, det.corners[3] * size.height)
          ..lineTo(det.corners[4] * size.width, det.corners[5] * size.height)
          ..lineTo(det.corners[6] * size.width, det.corners[7] * size.height)
          ..close();
        canvas.drawPath(path, outline);
      }

      final tp = TextPainter(
        text: TextSpan(
          text: det.registered
              ? '#${det.id} ${det.distMeters.toStringAsFixed(1)}m'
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
        Offset(det.cx * size.width - tp.width / 2,
            det.cy * size.height - tp.height - 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MarkerOverlayPainter oldDelegate) =>
      oldDelegate.frame != frame || oldDelegate.showUnknown != showUnknown;
}
