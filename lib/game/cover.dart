import 'model_geometry.dart';

/// Stationary registered cover obstacle (Level 2 shared-arena occlusion).
///
/// Represents a real physical barrier (desk edge, chair, cardboard shield)
/// registered in angular/world coordinates so shots and visuals agree.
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
}

/// Default tabletop cover preset players can toggle in Solo & Squad rooms.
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
