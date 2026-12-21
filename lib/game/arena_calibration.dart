import 'dart:math' as math;

import 'cover.dart';

/// Shared physical arena calibration anchored to a stationary reference marker.
///
/// Works without ARCore or a gyroscope by establishing a common yaw/pitch/scale
/// origin from a printed `tag36h11` anchor (default ID `10`).
class SharedArenaConfig {
  SharedArenaConfig({
    this.arenaId = 'default',
    this.originTagId = 10,
    this.yawOffsetDeg = 0.0,
    this.pitchOffsetDeg = 0.0,
    this.scale = 1.0,
    this.quality = 0.0,
    this.calibratedAtMs = 0,
    List<CoverObstacle>? obstacles,
    Set<int>? confirmedBy,
  })  : obstacles = obstacles ?? <CoverObstacle>[],
        confirmedBy = confirmedBy ?? <int>{};

  String arenaId;
  int originTagId;
  double yawOffsetDeg;
  double pitchOffsetDeg;
  double scale;
  double quality; // [0, 1]
  int calibratedAtMs;
  final List<CoverObstacle> obstacles;
  final Set<int> confirmedBy;

  bool get isCalibrated => quality >= 0.35;

  /// Records a stationary anchor marker observation and updates calibration quality.
  void calibrateFromAnchor({
    required double anchorYawDeg,
    required double anchorPitchDeg,
    required double anchorDistanceMeters,
    required double detectionMargin,
    required int nowMs,
    double expectedDistanceMeters = 2.0,
  }) {
    yawOffsetDeg = anchorYawDeg;
    pitchOffsetDeg = anchorPitchDeg;
    scale = anchorDistanceMeters > 0.25
        ? (expectedDistanceMeters / anchorDistanceMeters).clamp(0.4, 2.5)
        : 1.0;
    quality = (detectionMargin / 60.0).clamp(0.0, 1.0);
    calibratedAtMs = nowMs;
  }

  /// Transforms device-relative `(yaw, pitch)` into shared arena coordinates.
  (double, double) toArenaAngles(double deviceYawDeg, double devicePitchDeg) {
    return (
      _wrap(deviceYawDeg - yawOffsetDeg),
      (devicePitchDeg - pitchOffsetDeg).clamp(-45.0, 45.0),
    );
  }

  /// Transforms shared arena `(yaw, pitch)` back into device-relative coordinates.
  (double, double) toDeviceAngles(double arenaYawDeg, double arenaPitchDeg) {
    return (
      _wrap(arenaYawDeg + yawOffsetDeg),
      (arenaPitchDeg + pitchOffsetDeg).clamp(-45.0, 45.0),
    );
  }

  void confirmPlayer(int playerId) {
    confirmedBy.add(playerId);
  }

  void reset() {
    yawOffsetDeg = 0.0;
    pitchOffsetDeg = 0.0;
    scale = 1.0;
    quality = 0.0;
    calibratedAtMs = 0;
    confirmedBy.clear();
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'arenaId': arenaId,
        'originTagId': originTagId,
        'yawOffsetDeg': yawOffsetDeg,
        'pitchOffsetDeg': pitchOffsetDeg,
        'scale': scale,
        'quality': quality,
        'calibratedAtMs': calibratedAtMs,
        'confirmedBy': confirmedBy.toList()..sort(),
        'obstacles': [for (final o in obstacles) o.toMap()],
      };

  static SharedArenaConfig fromMap(Map<Object?, Object?> map) {
    double d(String k, double def) =>
        map[k] is num ? (map[k] as num).toDouble() : def;
    int i(String k, int def) =>
        map[k] is num ? (map[k] as num).toInt() : def;
    final rawConfirmed = map['confirmedBy'];
    final confirmed = <int>{
      if (rawConfirmed is List<Object?>)
        for (final v in rawConfirmed)
          if (v is num) v.toInt()
    };
    final rawObs = map['obstacles'];
    final obs = <CoverObstacle>[
      if (rawObs is List<Object?>)
        for (final item in rawObs)
          if (item is Map<Object?, Object?>) CoverObstacle.fromMap(item)
    ];
    return SharedArenaConfig(
      arenaId: map['arenaId'] is String ? map['arenaId'] as String : 'default',
      originTagId: i('originTagId', 10),
      yawOffsetDeg: d('yawOffsetDeg', 0.0),
      pitchOffsetDeg: d('pitchOffsetDeg', 0.0),
      scale: d('scale', 1.0).clamp(0.4, 2.5),
      quality: d('quality', 0.0).clamp(0.0, 1.0),
      calibratedAtMs: i('calibratedAtMs', 0),
      obstacles: obs,
      confirmedBy: confirmed,
    );
  }

  static double _wrap(double a) {
    final w = (a + 180.0) % 360.0;
    return (w < 0 ? w + 360.0 : w) - 180.0;
  }

  /// Helper computing angular error magnitude between two arena poses.
  static double angularDistance(
      double yawA, double pitchA, double yawB, double pitchB) {
    final dy = _wrap(yawA - yawB);
    final dp = pitchA - pitchB;
    return math.sqrt(dy * dy + dp * dp);
  }
}
