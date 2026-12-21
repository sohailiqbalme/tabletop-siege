import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/enemy.dart';

void main() {
  group('Enemy stats and damage', () {
    test('Drone has 1 HP, 10 score, 10 base damage', () {
      final Enemy drone = Enemy()
        ..reset(type: EnemyType.drone, angle: 0.0, travelDuration: 8.0);

      expect(drone.active, isTrue);
      expect(drone.hp, 1);
      expect(drone.type.baseDamage, 10);

      final int score = drone.applyHit();
      expect(score, 10);
      expect(drone.active, isFalse);
    });

    test('Tank takes 3 hits, awards 30 score, deals 25 base damage', () {
      final Enemy tank = Enemy()
        ..reset(type: EnemyType.tank, angle: 10.0, travelDuration: 6.5);

      expect(tank.hp, 3);
      expect(tank.type.baseDamage, 25);

      expect(tank.applyHit(), 0);
      expect(tank.hp, 2);
      expect(tank.active, isTrue);

      expect(tank.applyHit(), 0);
      expect(tank.hp, 1);
      expect(tank.active, isTrue);

      expect(tank.applyHit(), 30);
      expect(tank.active, isFalse);
    });
  });

  group('Enemy approach and pooling reset', () {
    test('update advances progress and signals base impact at progress 1.0', () {
      final Enemy drone = Enemy()
        ..reset(type: EnemyType.drone, angle: 0.0, travelDuration: 4.0);

      expect(drone.update(2.0), isFalse);
      expect(drone.progress, closeTo(0.5, 1e-6));

      expect(drone.update(2.5), isTrue);
      expect(drone.progress, 1.0);
    });

    test('reset completely clears prior pooled state', () {
      final Enemy pooled = Enemy()
        ..reset(type: EnemyType.tank, angle: 170.0, travelDuration: 5.0);

      pooled.update(3.0);
      pooled.applyHit();
      expect(pooled.hp, 2);
      expect(pooled.progress, greaterThan(0.0));
      expect(pooled.hitFlashTimer, greaterThan(0.0));

      pooled.reset(type: EnemyType.drone, angle: -25.0, travelDuration: 8.0);
      expect(pooled.active, isTrue);
      expect(pooled.type, EnemyType.drone);
      expect(pooled.angle, closeTo(-25.0, 1e-6));
      expect(pooled.travelDuration, 8.0);
      expect(pooled.hp, 1);
      expect(pooled.maxHp, 1);
      expect(pooled.progress, 0.0);
      expect(pooled.hitFlashTimer, 0.0);
    });

    test('detects off-screen position accurately outside 60 deg FOV', () {
      final Enemy enemy = Enemy()
        ..reset(type: EnemyType.drone, angle: 40.0, travelDuration: 8.0);

      expect(enemy.isOffScreen(0.0, 360.0), isTrue);
      expect(enemy.isOffScreen(25.0, 360.0), isFalse);
    });

    test('screenScale grows monotonically as enemy approaches', () {
      final Enemy enemy = Enemy()
        ..reset(type: EnemyType.tank, angle: 0.0, travelDuration: 8.0);

      final double farScale = enemy.screenScale();
      enemy.update(4.0);
      final double midScale = enemy.screenScale();
      enemy.update(4.0);
      final double nearScale = enemy.screenScale();

      expect(midScale, greaterThan(farScale));
      expect(nearScale, greaterThan(midScale));
    });
  });
}
