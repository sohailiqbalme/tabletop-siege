import 'model_geometry.dart';

/// Explicit distinction between visual tracking loss (Level 1) and registered
/// obstacle occlusion (Level 2) — never conflates tracking loss with cover.
enum VisibilityOutcome {
  clear,
  occludedByCover,
  visibilityLost,
}

/// Stationary registered cover obstacle (Level 2 shared-arena occlusion).
class CoverObstacle {
  const CoverObstacle({
    required this.id,
    required this.label,
    required this.yawDegrees,
    required this.pitchDegrees,
    required this.progress,
    required this.width,
    required this.height,
    required this.depth,
  });

  final int id;
  final String label;
  final double yawDegrees;
  final double pitchDegrees;
  final double progress;
  final double width;
  final double height;
  final double depth;

  Vec3 get origin => enemyOrigin(yawDegrees, pitchDegrees, progress);

  Cuboid get collider => Cuboid(
        'cover',
        '38bdf8',
        origin,
        Vec3(width, height, depth),
        true,
      );

  CoverObstacle copyWith({
    String? label,
    double? yawDegrees,
    double? pitchDegrees,
    double? progress,
    double? width,
    double? height,
    double? depth,
  }) =>
      CoverObstacle(
        id: id,
        label: label ?? this.label,
        yawDegrees: yawDegrees ?? this.yawDegrees,
        pitchDegrees: pitchDegrees ?? this.pitchDegrees,
        progress: progress ?? this.progress,
        width: width ?? this.width,
        height: height ?? this.height,
        depth: depth ?? this.depth,
      );

  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'label': label,
        'yawDegrees': yawDegrees,
        'pitchDegrees': pitchDegrees,
        'progress': progress,
        'width': width,
        'height': height,
        'depth': depth,
      };

  factory CoverObstacle.fromMap(Map<Object?, Object?> map) {
    double d(String k, double def) =>
        map[k] is num ? (map[k] as num).toDouble() : def;
    int i(String k, int def) =>
        map[k] is num ? (map[k] as num).toInt() : def;
    return CoverObstacle(
      id: i('id', 1),
      label: map['label'] is String ? map['label'] as String : 'Barrier',
      yawDegrees: d('yawDegrees', 0.0),
      pitchDegrees: d('pitchDegrees', 0.0),
      progress: d('progress', 0.7).clamp(0.1, 0.95),
      width: d('width', 1.0).clamp(0.2, 4.0),
      height: d('height', 1.0).clamp(0.2, 3.0),
      depth: d('depth', 0.35).clamp(0.1, 2.0),
    );
  }
}

/// Manages stationary registered physical cover obstacles for occlusion checks.
class CoverManager {
  const CoverManager({this.obstacles = defaultBarriers});

  final List<CoverObstacle> obstacles;

  static const List<CoverObstacle> defaultBarriers = <CoverObstacle>[
    CoverObstacle(
      id: 1,
      label: 'Left Barrier',
      yawDegrees: -24.0,
      pitchDegrees: -5.0,
      progress: 0.72,
      width: 1.35,
      height: 0.95,
      depth: 0.35,
    ),
    CoverObstacle(
      id: 2,
      label: 'Right Barrier',
      yawDegrees: 24.0,
      pitchDegrees: -5.0,
      progress: 0.72,
      width: 1.35,
      height: 0.95,
      depth: 0.35,
    ),
  ];

  CoverManager withObstacle(CoverObstacle next) => CoverManager(
        obstacles: <CoverObstacle>[
          for (final o in obstacles)
            if (o.id != next.id) o,
          next,
        ],
      );

  CoverManager withoutObstacle(int id) => CoverManager(
        obstacles: <CoverObstacle>[
          for (final o in obstacles)
            if (o.id != id) o,
        ],
      );

  /// Evaluates Level 1 visual visibility separately from Level 2 cover occlusion.
  VisibilityOutcome evaluateVisibility({
    required bool markerVisible,
    required Ray3 ray,
    required double targetDistance,
  }) {
    if (!markerVisible) return VisibilityOutcome.visibilityLost;
    return isBlocked(ray, targetDistance)
        ? VisibilityOutcome.occludedByCover
        : VisibilityOutcome.clear;
  }

  /// Returns `true` if a registered obstacle occludes [ray] before [targetDistance].
  bool isBlocked(Ray3 ray, double targetDistance) {
    for (final obstacle in obstacles) {
      final hit = intersectCuboid(ray, obstacle.collider);
      if (hit != null && hit < targetDistance) {
        return true;
      }
    }
    return false;
  }

  /// Distance to the nearest obstacle hit along [ray], or `null` if clear.
  double? nearestHit(Ray3 ray) {
    double? best;
    for (final obstacle in obstacles) {
      final hit = intersectCuboid(ray, obstacle.collider);
      if (hit != null && (best == null || hit < best)) {
        best = hit;
      }
    }
    return best;
  }
}
