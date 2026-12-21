import 'aim_math.dart';

/// Enemy archetypes supported in Tabletop Siege.
enum EnemyType {
  drone,
  tank,
  interceptor,
  carrier,
}

/// Static gameplay stats and rendering cues per enemy archetype.
extension EnemyTypeStats on EnemyType {
  int get maxHp => switch (this) {
        EnemyType.drone => 1,
        EnemyType.tank => 3,
        EnemyType.interceptor => 2,
        EnemyType.carrier => 8,
      };

  int get scoreValue => switch (this) {
        EnemyType.drone => 10,
        EnemyType.tank => 30,
        EnemyType.interceptor => 20,
        EnemyType.carrier => 100,
      };

  int get baseDamage => switch (this) {
        EnemyType.drone => 10,
        EnemyType.tank => 25,
        EnemyType.interceptor => 15,
        EnemyType.carrier => 12,
      };

  String get spriteKey => switch (this) {
        EnemyType.drone => 'drone.png',
        EnemyType.tank => 'tank.png',
        EnemyType.interceptor => 'drone.png',
        EnemyType.carrier => 'tank.png',
      };

  double get baseSizeFactor => switch (this) {
        EnemyType.drone => 1.0,
        EnemyType.tank => 1.28,
        EnemyType.interceptor => 1.0,
        EnemyType.carrier => 1.6,
      };

  /// Relative vertical anchor on screen (0 = top, 1 = bottom).
  double get verticalAnchor => switch (this) {
        EnemyType.drone => 0.40,
        EnemyType.tank => 0.56,
        EnemyType.interceptor => 0.4,
        EnemyType.carrier => 0.4,
      };
}

/// Reusable pooled enemy entity representing an approaching Drone or Tank.
class Enemy implements Target, DynamicEnemyType {
  @override
  String get modelName => switch (type) {
        EnemyType.drone => "scout",
        EnemyType.interceptor => "interceptor",
        EnemyType.tank => "tank",
        EnemyType.carrier => "carrier"
      };
  @override
  int id = 0;
  @override
  double pitch = 0;
  @override
  bool active = false;
  int age = 0, flight = 0, restore = 0, pulse = 0, first = -1, contributors = 0;
  bool armored = false;
  double origin = 0;
  final armorHits = List.filled(4, 0), recent = List.filled(4, -1000);
  int? shownSegments;
  int get segments {
    if (shownSegments != null) return shownSegments!;
    var best = 0;
    for (final n in armorHits) {
      if (n > best) best = n;
    }
    return armored ? 4 - best : 0;
  }

  void reform() {
    armored = true;
    restore = 0;
    first = -1;
    armorHits.fillRange(0, 4, 0);
    recent.fillRange(0, 4, -1000);
  }

  EnemyType type = EnemyType.drone;
  @override
  double angle = 0.0;
  @override
  double progress = 0.0;
  double travelDuration = 8.0;
  int hp = 1;
  int maxHp = 1;
  double hitFlashTimer = 0.0;

  /// Reinitializes this pooled instance for a newly spawned enemy.
  void reset({
    required EnemyType type,
    required double angle,
    required double travelDuration,
    int id = 0,
    double pitch = 0,
  }) {
    active = true;
    this.id = id;
    this.pitch = pitch;
    age = flight = restore = pulse = contributors = 0;
    first = -1;
    armored = false;
    origin = angle;
    armorHits.fillRange(0, 4, 0);
    recent.fillRange(0, 4, -1000);
    this.type = type;
    this.angle = wrapAngleDegrees(angle);
    progress = 0.0;
    this.travelDuration = travelDuration > 0.1 ? travelDuration : 0.1;
    maxHp = type.maxHp;
    hp = maxHp;
    hitFlashTimer = 0.0;
  }

  /// Returns this instance to the pool without allocating.
  void deactivate() {
    active = false;
    progress = 0.0;
    hitFlashTimer = 0.0;
  }

  /// Advances approach progress. Returns `true` when the enemy hits the base.
  bool update(double dt) {
    if (!active) return false;
    if (hitFlashTimer > 0.0) {
      hitFlashTimer = (hitFlashTimer - dt).clamp(0.0, 1.0);
    }
    progress += dt / travelDuration;
    if (progress >= 1.0) {
      progress = 1.0;
      return true;
    }
    return false;
  }

  /// Applies 1 hit of damage.
  ///
  /// Returns awarded score (`type.scoreValue`) when destroyed, or `0` if alive.
  int applyHit() {
    if (!active) return 0;
    hp -= 1;
    hitFlashTimer = 0.12;
    if (hp <= 0) {
      final int reward = type.scoreValue;
      deactivate();
      return reward;
    }
    return 0;
  }

  /// Signed angular delta from player heading into `[-180, 180)`.
  double angleDiffFrom(double myAngle) => normalizeAngleDiff(angle, myAngle);

  /// Projected horizontal screen coordinate for the given player heading.
  double screenX(
    double myAngle,
    double screenWidth, {
    double fovDegrees = cameraFovDegrees,
  }) {
    return projectAngleToScreenX(
      angleDiffFrom(myAngle),
      screenWidth,
      fovDegrees: fovDegrees,
    );
  }

  /// Returns `true` when the enemy center lies outside horizontal bounds.
  bool isOffScreen(
    double myAngle,
    double screenWidth, {
    double fovDegrees = cameraFovDegrees,
  }) {
    final double x = screenX(myAngle, screenWidth, fovDegrees: fovDegrees);
    return x < 0.0 || x > screenWidth;
  }

  /// Visual perspective scale factor growing smoothly as progress approaches 1.
  double screenScale() {
    final double clamped = progress.clamp(0.0, 1.0);
    return 0.30 + (clamped * clamped * 0.35 + clamped * 0.55);
  }
}
