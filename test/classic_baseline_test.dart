import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/wave_manager.dart';

void main() {
  test('classic campaign keeps all 24 spawns and their kill rewards', () {
    final waves = WaveManager(random: Random(27));
    final slot = Enemy();
    var score = 0;
    var kills = 0;
    var tanks = 0;
    for (var tick = 0; tick < 3000 && !waves.allWavesCleared; tick++) {
      if (!waves.shouldSpawn(1 / 30, 0)) continue;
      final spec = waves.nextEnemySpec();
      slot.reset(
        type: spec.type,
        angle: spec.angle,
        travelDuration: spec.travelDuration,
      );
      if (slot.type == EnemyType.tank) tanks++;
      while (slot.active) {
        score += slot.applyHit();
      }
      expect(slot.applyHit(), 0);
      kills++;
      waves.onEnemyResolved(0);
    }
    expect(waves.allWavesCleared, isTrue);
    expect(kills, 24);
    expect(tanks, greaterThan(0));
    expect(score, 240 + 20 * tanks);
  });
}
