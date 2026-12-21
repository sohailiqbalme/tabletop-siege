import 'dart:math' as math;
import 'model_geometry.dart';

const cameraFovDegrees = 60.0;
const radians = math.pi / 180;

double wrapAngleDegrees(double a) => (a + 180) % 360 - 180;
double normalizeAngleDiff(double a, double b) => wrapAngleDegrees(a - b);
double focal(double width, [double fov = cameraFovDegrees]) =>
    width / (2 * math.tan(fov * radians / 2));
double verticalFov(double w, double h) =>
    2 * math.atan(h / (2 * focal(w))) / radians;
double projectAngleToScreenX(double d, double width,
    {double fovDegrees = cameraFovDegrees}) {
  if (d.abs() > fovDegrees / 2) {
    return d.isNegative ? double.negativeInfinity : double.infinity;
  }
  return width / 2 + focal(width, fovDegrees) * math.tan(d * radians);
}

double projectY(double d, double w, double h) {
  if (d.abs() > verticalFov(w, h) / 2) {
    return d.isNegative ? double.infinity : double.negativeInfinity;
  }
  return h / 2 - focal(w) * math.tan(d * radians);
}

double applyGyroDelta(double angle, double y, double dt) =>
    wrapAngleDegrees(angle - y * dt / radians);
double applyDragDelta(double angle, double dx, double width,
        {double fovDegrees = cameraFovDegrees}) =>
    width <= 0 ? angle : wrapAngleDegrees(angle - dx * fovDegrees / width);
double errorSquared(double yaw, double pitch) =>
    yaw * yaw / 36 + pitch * pitch / 25;
bool isAngleHit(double yaw, [double pitch = 0]) =>
    errorSquared(yaw, pitch) <= 1;

abstract interface class Target {
  int get id;
  bool get active;
  double get angle;
  double get pitch;
  double get progress;
}

T? choose<T extends Target>(List<T> enemies, double yaw, double pitch) {
  final ray = centerRay(yaw, pitch);
  final hit = firstModelHit(ray, [
    for (final e in enemies)
      if (e.active)
        (
          e.id,
          e is DynamicEnemyType ? (e as DynamicEnemyType).modelName : 'scout',
          enemyOrigin(e.angle, e.pitch, e.progress)
        )
  ]);
  if (hit == null) return null;
  for (final e in enemies) {
    if (e.active && e.id == hit.$1) return e;
  }
  return null;
}

abstract interface class DynamicEnemyType {
  String get modelName;
}
