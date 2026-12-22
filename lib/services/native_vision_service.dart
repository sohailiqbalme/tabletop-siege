import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../game/person_gate.dart';
import 'device_capability.dart';
import 'marker_tracker.dart';
import 'tracking_manager.dart';

/// Lifecycle status of the native CameraX + AprilTag pipeline.
enum VisionStatus {
  idle,
  initializing,
  running,
  permissionDenied,
  unavailable,
  error,
}

/// Transforms normalized sensor coordinates into display coordinates for `rotationDeg`.
(double, double) transformNormalizedPoint(double x, double y, int rotationDeg) {
  return switch (rotationDeg % 360) {
    90 => (1.0 - y, x),
    180 => (1.0 - x, 1.0 - y),
    270 => (y, 1.0 - x),
    _ => (x, y),
  };
}

/// Compact metadata for one AprilTag observation returned over JNI.
@immutable
class DetectedMarker {
  const DetectedMarker({
    required this.id,
    required this.registered,
    required this.margin,
    required this.cx,
    required this.cy,
    required this.corners,
    required this.yawDeg,
    required this.pitchDeg,
    required this.distMeters,
  });

  final int id;
  final bool registered;
  final double margin;
  final double cx;
  final double cy;
  final List<double> corners; // 8 normalized coords: [x0,y0, x1,y1, x2,y2, x3,y3]
  final double yawDeg;
  final double pitchDeg;
  final double distMeters;

  double get confidence => (margin / 60.0).clamp(0.0, 1.0);

  factory DetectedMarker.fromMap(Map<Object?, Object?> m) {
    double d(String k) => m[k] is num ? (m[k] as num).toDouble() : 0.0;
    final rawCorners = m['corners'];
    final corners = rawCorners is List<Object?>
        ? rawCorners
            .map((e) => e is num ? e.toDouble() : 0.0)
            .toList(growable: false)
        : const <double>[];
    return DetectedMarker(
      id: m['id'] is num ? (m['id'] as num).toInt() : -1,
      registered: m['registered'] == true,
      margin: d('margin'),
      cx: d('cx'),
      cy: d('cy'),
      corners: corners,
      yawDeg: d('yawDeg'),
      pitchDeg: d('pitchDeg'),
      distMeters: d('distMeters'),
    );
  }
}

/// Compact per-analysis-frame payload from native Kotlin (never contains raw pixels).
@immutable
class VisionFrame {
  const VisionFrame({
    required this.frameWidth,
    required this.frameHeight,
    required this.rotationDeg,
    required this.analysisMs,
    required this.fps,
    required this.nativeAvailable,
    required this.markers,
    required this.timestampMs,
    this.persons = const <PersonBox>[],
    this.personDetectionAvailable = false,
    this.personsTimestampMs = 0,
  });

  final int frameWidth;
  final int frameHeight;
  final int rotationDeg;
  final double analysisMs;
  final double fps;
  final bool nativeAvailable;
  final List<DetectedMarker> markers;
  final int timestampMs;

  /// ML Kit pose detections (display-normalized), v8/v10 person gate.
  final List<PersonBox> persons;
  final bool personDetectionAvailable;

  /// Timestamp (same clock domain as [timestampMs]) when [persons] was last updated.
  final int personsTimestampMs;

  static const VisionFrame empty = VisionFrame(
    frameWidth: 640,
    frameHeight: 480,
    rotationDeg: 0,
    analysisMs: 0.0,
    fps: 0.0,
    nativeAvailable: false,
    markers: <DetectedMarker>[],
    timestampMs: 0,
  );

  factory VisionFrame.fromMap(Map<Object?, Object?> map) {
    int i(String k, int def) =>
        map[k] is num ? (map[k] as num).toInt() : def;
    double d(String k) => map[k] is num ? (map[k] as num).toDouble() : 0.0;

    final rawMarkers = map['markers'];
    final markers = <DetectedMarker>[];
    if (rawMarkers is List<Object?>) {
      for (final item in rawMarkers) {
        if (item is Map<Object?, Object?>) {
          markers.add(DetectedMarker.fromMap(item));
        }
      }
    }

    final rawPersons = map['persons'];
    final persons = <PersonBox>[];
    if (rawPersons is List<Object?>) {
      for (final item in rawPersons) {
        if (item is Map<Object?, Object?>) {
          double pd(String k) =>
              item[k] is num ? (item[k] as num).toDouble() : 0.0;
          final rawSegments = item['segments'];
          final segments = <BodySegment>[];
          if (rawSegments is List<Object?>) {
            for (final seg in rawSegments) {
              if (seg is Map<Object?, Object?>) {
                double sd(String k) =>
                    seg[k] is num ? (seg[k] as num).toDouble() : 0.0;
                segments.add(BodySegment(
                  x1: sd('x1'),
                  y1: sd('y1'),
                  x2: sd('x2'),
                  y2: sd('y2'),
                  radius: sd('r'),
                ));
              }
            }
          }
          persons.add(PersonBox(
            left: pd('left'),
            top: pd('top'),
            right: pd('right'),
            bottom: pd('bottom'),
            headX: item['headX'] is num ? pd('headX') : -1,
            headY: item['headY'] is num ? pd('headY') : -1,
            confidence: pd('confidence'),
            segments: segments,
          ));
        }
      }
    }

    return VisionFrame(
      frameWidth: i('frameW', 640),
      frameHeight: i('frameH', 480),
      rotationDeg: i('rotationDeg', 0),
      analysisMs: d('analysisMs'),
      fps: d('fps'),
      nativeAvailable: map['nativeAvailable'] == true,
      markers: markers,
      timestampMs: i('timestampMs', 0),
      persons: persons,
      personDetectionAvailable: map['personDetectionAvailable'] == true,
      personsTimestampMs: i('personsTimestampMs', 0),
    );
  }
}

/// Bridges native CameraX + AprilTag JNI into [MarkerTracker] and [TrackingManager].
class NativeVisionService {
  NativeVisionService({
    MarkerTracker? markerTracker,
    TrackingManager? trackingManager,
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
    Future<PermissionStatus> Function()? permissionCheck,
    Future<PermissionStatus> Function()? permissionRequest,
  })  : markerTracker = markerTracker ?? MarkerTracker(),
        trackingManager = trackingManager ?? TrackingManager(),
        _methodChannel = methodChannel ?? const MethodChannel('siege/vision'),
        _eventChannel =
            eventChannel ?? const EventChannel('siege/vision_events'),
        _permissionCheck = permissionCheck,
        _permissionRequest = permissionRequest {
    _registerDefaultSessionMarkers();
  }

  static const int alphaPlayerTagId = 0;
  static const int bravoPlayerTagId = 1;
  static const int charliePlayerTagId = 2;
  static const int deltaPlayerTagId = 3;
  static const List<int> playerTagIds = [0, 1, 2, 3];
  static const int arenaAnchorTagId = 10;
  static const int coverLeftTagId = 20;
  static const int coverRightTagId = 21;

  final MarkerTracker markerTracker;
  final TrackingManager trackingManager;
  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final Future<PermissionStatus> Function()? _permissionCheck;
  final Future<PermissionStatus> Function()? _permissionRequest;

  final ValueNotifier<VisionStatus> statusNotifier =
      ValueNotifier<VisionStatus>(VisionStatus.idle);
  final ValueNotifier<int?> textureIdNotifier = ValueNotifier<int?>(null);
  final ValueNotifier<VisionFrame> frameNotifier =
      ValueNotifier<VisionFrame>(VisionFrame.empty);
  final ValueNotifier<int> rejectedUnknownCountNotifier = ValueNotifier<int>(0);
  final ValueNotifier<String> errorMessageNotifier = ValueNotifier<String>('');

  StreamSubscription<dynamic>? _eventSub;
  bool _disposed = false;
  bool _nativeAvailable = false;
  int _lastEventMs = 0;
  int _lastFrameWallMs = 0;
  int _lastPersonsSourceTs = 0;
  int _lastPersonsWallMs = 0;
  Timer? _staleTimer;

  bool get nativeAvailable => _nativeAvailable;

  /// Wall-clock timestamp (ms since epoch) when the latest frame was ingested.
  /// Avoids comparing Dart wall time against Android `elapsedRealtime()`.
  int get lastFrameWallMs => _lastFrameWallMs;

  /// Wall-clock timestamp (ms since epoch) when ML Kit persons were last updated.
  int get lastPersonsWallMs => _lastPersonsWallMs;

  /// Age in ms of the latest camera frame, or `null` if no frame has arrived yet.
  int? frameAgeMs(int nowWallMs) =>
      _lastFrameWallMs <= 0 ? null : nowWallMs - _lastFrameWallMs;

  /// Age in ms of the latest non-empty ML Kit person update, or `null`.
  int? personsAgeMs(int nowWallMs) =>
      _lastPersonsWallMs <= 0 ? null : nowWallMs - _lastPersonsWallMs;

  void _registerDefaultSessionMarkers() {
    markerTracker
      ..register(VisualMarker(
          id: alphaPlayerTagId,
          role: MarkerRole.player,
          label: 'Alpha Player',
          ownerPlayerId: 0))
      ..register(VisualMarker(
          id: bravoPlayerTagId,
          role: MarkerRole.player,
          label: 'Bravo Player',
          ownerPlayerId: 1))
      ..register(VisualMarker(
          id: charliePlayerTagId,
          role: MarkerRole.player,
          label: 'Charlie Player',
          ownerPlayerId: 2))
      ..register(VisualMarker(
          id: deltaPlayerTagId,
          role: MarkerRole.player,
          label: 'Delta Player',
          ownerPlayerId: 3))
      ..register(VisualMarker(
          id: arenaAnchorTagId,
          role: MarkerRole.anchor,
          label: 'Arena Anchor'))
      ..register(VisualMarker(
          id: coverLeftTagId, role: MarkerRole.cover, label: 'Cover Left'))
      ..register(VisualMarker(
          id: coverRightTagId, role: MarkerRole.cover, label: 'Cover Right'));
  }

  List<int> get registeredIds =>
      markerTracker.markers.map((m) => m.id).toList(growable: false);

  /// Updates the active session-linked marker registry on both Dart & Kotlin sides.
  Future<void> syncRegisteredMarkers() async {
    try {
      await _methodChannel.invokeMethod<void>('setRegisteredIds', registeredIds);
    } on Object {
      // Safe fallback when running on non-Android/test hosts.
    }
  }

  /// Requests camera permission if needed and starts native CameraX + AprilTag.
  Future<void> start({
    int? targetFps,
    double tagSizeMeters = 0.16,
    double fovDeg = 60.0,
    double minMargin = 25.0,
  }) async {
    if (_disposed) return;
    statusNotifier.value = VisionStatus.initializing;
    errorMessageNotifier.value = '';

    try {
      final PermissionStatus initial = _permissionCheck != null
          ? await _permissionCheck()
          : await Permission.camera.status;
      PermissionStatus status = initial;
      if (status.isDenied) {
        status = _permissionRequest != null
            ? await _permissionRequest()
            : await Permission.camera.request();
      }
      if (_disposed) return;
      if (!status.isGranted) {
        statusNotifier.value = VisionStatus.permissionDenied;
        errorMessageNotifier.value = 'Camera permission denied.';
        return;
      }

      final profile = DeviceCapabilityManager.instance.profile;
      final fps = targetFps ?? (profile == QualityProfile.lite ? 10 : 15);
      final decimate = profile == QualityProfile.lite ? 2.5 : 2.0;

      final response =
          await _methodChannel.invokeMapMethod<String, Object?>('start', {
        'targetFps': fps,
        'quadDecimate': decimate,
        'threads': profile == QualityProfile.lite ? 1 : 2,
        'fovDeg': fovDeg,
        'tagSizeMeters': tagSizeMeters,
        'minMargin': minMargin,
        'registeredIds': registeredIds,
      });

      if (_disposed) {
        await stop();
        return;
      }

      final textureId = response?['textureId'];
      if (textureId is! num) {
        statusNotifier.value = VisionStatus.unavailable;
        errorMessageNotifier.value = 'Native camera texture unavailable.';
        return;
      }

      _nativeAvailable = response?['nativeAvailable'] == true;
      textureIdNotifier.value = textureId.toInt();
      _attachEventStream();
      _armStaleMonitor();
      trackingManager.beginRecovery();
      statusNotifier.value = VisionStatus.running;
    } on MissingPluginException {
      statusNotifier.value = VisionStatus.unavailable;
      errorMessageNotifier.value = 'Native vision plugin unavailable.';
    } on PlatformException catch (e) {
      statusNotifier.value = VisionStatus.error;
      errorMessageNotifier.value = e.message ?? 'CameraX startup failed.';
    } on Object {
      statusNotifier.value = VisionStatus.unavailable;
      errorMessageNotifier.value = 'Camera hardware unavailable.';
    }
  }

  void _attachEventStream() {
    _eventSub?.cancel();
    _eventSub = _eventChannel.receiveBroadcastStream().listen(
      (dynamic raw) {
        if (_disposed || raw is! Map<Object?, Object?>) return;
        ingestFrame(VisionFrame.fromMap(raw));
      },
      onError: (Object _) {
        if (!_disposed) {
          trackingManager.onReferenceMissing(2.5);
        }
      },
    );
  }

  /// Processes a parsed detection frame (also exposed for deterministic unit tests).
  void ingestFrame(VisionFrame frame) {
    final int wallNow = DateTime.now().millisecondsSinceEpoch;
    final int now = frame.timestampMs > 0 ? frame.timestampMs : wallNow;
    // Reject strictly stale out-of-order frames.
    if (_lastEventMs > 0 && now < _lastEventMs) return;
    _lastEventMs = now;
    _lastFrameWallMs = wallNow;
    if (frame.personsTimestampMs > 0) {
      if (frame.personsTimestampMs != _lastPersonsSourceTs) {
        _lastPersonsSourceTs = frame.personsTimestampMs;
        _lastPersonsWallMs = frame.persons.isNotEmpty ? wallNow : 0;
      }
    } else if (frame.persons.isNotEmpty) {
      _lastPersonsWallMs = wallNow;
    } else {
      _lastPersonsWallMs = 0;
    }
    _nativeAvailable = frame.nativeAvailable;

    // Deduplicate identical marker IDs within one frame, keeping highest margin.
    final deduped = <int, DetectedMarker>{};
    for (final det in frame.markers) {
      final prev = deduped[det.id];
      if (prev == null || det.margin > prev.margin) {
        deduped[det.id] = det;
      }
    }

    int unknownInFrame = 0;
    double bestRegisteredConf = 0.0;
    for (final det in deduped.values) {
      final accepted = markerTracker.observe(
        id: det.id,
        confidence: det.confidence,
        yawDegrees: det.yawDeg,
        pitchDegrees: det.pitchDeg,
        distanceMeters: det.distMeters,
        nowMs: now,
      );
      if (accepted) {
        if (det.confidence > bestRegisteredConf) {
          bestRegisteredConf = det.confidence;
        }
      } else {
        unknownInFrame++;
      }
    }
    markerTracker.expireStale(now, timeoutMs: 450);

    if (unknownInFrame > 0) {
      rejectedUnknownCountNotifier.value += unknownInFrame;
    }
    if (bestRegisteredConf > 0.0) {
      trackingManager.onReferenceSeen(bestRegisteredConf);
    } else {
      trackingManager.onReferenceMissing(0.10);
    }
    frameNotifier.value = frame;
  }

  /// Dynamically adjusts native analysis FPS (e.g. for battery saver / thermal throttle).
  Future<void> setTargetFps(int fps) async {
    try {
      await _methodChannel.invokeMethod<void>('setTargetFps', fps.clamp(4, 24));
    } on Object {
      // Ignore on unsupported hosts.
    }
  }

  void _armStaleMonitor() {
    _staleTimer?.cancel();
    _staleTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_disposed || statusNotifier.value != VisionStatus.running) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_lastEventMs > 0 && now - _lastEventMs > 900) {
        markerTracker.expireStale(now);
        trackingManager.onReferenceMissing(0.5);
      }
    });
  }

  /// Stops camera & detector cleanly on pause or exit.
  Future<void> stop() async {
    _staleTimer?.cancel();
    _staleTimer = null;
    await _eventSub?.cancel();
    _eventSub = null;
    textureIdNotifier.value = null;
    try {
      await _methodChannel.invokeMethod<void>('stop');
    } on Object {
      // Ignore cleanup errors on unavailable platforms.
    }
    if (!_disposed && statusNotifier.value == VisionStatus.running) {
      statusNotifier.value = VisionStatus.idle;
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    statusNotifier.dispose();
    textureIdNotifier.dispose();
    frameNotifier.dispose();
    rejectedUnknownCountNotifier.dispose();
    errorMessageNotifier.dispose();
    trackingManager.dispose();
  }
}
