import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/aim_math.dart';
import 'package:tabletop_siege/game/enemy.dart';

Enemy bot(EnemyType type, double angle, double pitch, double progress) {
  final e = Enemy()
    ..reset(type: type, angle: angle, travelDuration: 8, id: 7, pitch: pitch);
  e.progress = progress;
  return e;
}

void main() {
  group('whole-body bot hit fallback', () {
    test('off-center shot on bot body registers damage', () {
      final tank = bot(EnemyType.tank, 10, 0, 0.8);
      // Aim several degrees off the exact center: still on the body.
      final hit = choose([tank], 4, 3);
      expect(hit, same(tank));
      final hpBefore = tank.hp;
      tank.applyHit();
      expect(tank.hp, hpBefore - 1);
      expect(tank.active, isTrue); // HP remains, not instant perfect-spot kill
    });

    test('closer bot has a bigger hittable body', () {
      final far = bot(EnemyType.drone, 20, 0, 0.0);
      final near = bot(EnemyType.drone, 20, 0, 1.0);
      expect(choose([far], 10, 0), isNull);
      expect(choose([near], 10, 0), same(near));
    });

    test('wild miss still misses', () {
      final drone = bot(EnemyType.drone, 40, 20, 0.5);
      expect(choose([drone], 0, 0), isNull);
    });

    test('nearest bot in the body zone is chosen', () {
      final a = bot(EnemyType.drone, 8, 0, 0.5)..id = 1;
      final b = bot(EnemyType.drone, -8, 0, 0.5)..id = 2;
      expect(choose([a, b], 5, 0), same(a));
    });
  });
}
