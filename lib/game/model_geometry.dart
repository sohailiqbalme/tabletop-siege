import 'dart:convert';
import 'dart:math' as math;

class Vec3 {
  const Vec3(this.x, this.y, this.z);
  final double x, y, z;
  Vec3 operator +(Vec3 b) => Vec3(x + b.x, y + b.y, z + b.z);
  Vec3 operator -(Vec3 b) => Vec3(x - b.x, y - b.y, z - b.z);
  Vec3 scale(double s) => Vec3(x * s, y * s, z * s);
}

class Ray3 {
  const Ray3(this.origin, this.direction);
  final Vec3 origin, direction;
}

class Cuboid {
  const Cuboid(this.group, this.color, this.center, this.size, this.solid);
  final String group, color;
  final Vec3 center, size;
  final bool solid;
  static Cuboid fromRow(List<dynamic> row, Map<String, dynamic> palette) =>
      Cuboid(
          row[0] as String,
          palette[row[1]] as String,
          Vec3((row[2] as num).toDouble(), (row[3] as num).toDouble(),
              (row[4] as num).toDouble()),
          Vec3((row[5] as num).toDouble(), (row[6] as num).toDouble(),
              (row[7] as num).toDouble()),
          row[8] as bool);
}

class SiegeModels {
  SiegeModels._(this.models);
  final Map<String, List<Cuboid>> models;
  factory SiegeModels.parse(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    final palette = data['palette'] as Map<String, dynamic>;
    return SiegeModels._((data['models'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(
            key,
            (value as List<dynamic>)
                .map((row) => Cuboid.fromRow(row as List<dynamic>, palette))
                .toList(growable: false))));
  }
}

/// Positive ray distance to a solid cuboid. A rotated group is transformed
/// into its local frame before intersection, so drawing and collision can agree.
double? intersectCuboid(Ray3 ray, Cuboid box, {double yaw = 0}) {
  if (!box.solid) return null;
  final c = math.cos(-yaw), s = math.sin(-yaw);
  Vec3 rotate(Vec3 p) => Vec3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
  final o = rotate(ray.origin - box.center);
  final d = rotate(ray.direction);
  var near = double.negativeInfinity;
  var far = double.infinity;
  for (final axis in <(double, double, double)>[
    (o.x, d.x, box.size.x / 2),
    (o.y, d.y, box.size.y / 2),
    (o.z, d.z, box.size.z / 2)
  ]) {
    final (position, velocity, half) = axis;
    if (velocity.abs() < 1e-9) {
      if (position.abs() > half) return null;
      continue;
    }
    final a = (-half - position) / velocity;
    final b = (half - position) / velocity;
    near = math.max(near, math.min(a, b));
    far = math.min(far, math.max(a, b));
    if (far < near) return null;
  }
  if (far <= 0) return null;
  return near > 0 ? near : far;
}

(int, double)? firstSolid(Ray3 ray, List<Cuboid> boxes) {
  int? index;
  var distance = double.infinity;
  for (var i = 0; i < boxes.length; i++) {
    final hit = intersectCuboid(ray, boxes[i]);
    if (hit != null && hit < distance) {
      index = i;
      distance = hit;
    }
  }
  return index == null ? null : (index, distance);
}
