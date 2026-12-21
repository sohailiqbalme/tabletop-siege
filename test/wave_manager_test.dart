import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/wave_manager.dart';

void main() {
  group('WaveManager configuration and scaling', () {
    test('defines 3 waves with faster travel times each wave', () {
      expect(WaveManager.totalWaves, 3);
      expect(WaveManager.waves.length, 3);
      expect(WaveManager.waves[0].travelDuration, 8.0);
      expect(WaveManager.waves[1].travelDuration, 6.5);
      expect(WaveManager.waves[2].travelDuration, 5.0);
    });

    test('enforces maximum of 6 active enemies on screen', () {
      final WaveManager manager = WaveManager(random: math.Random(1));
      expect(manager.shouldSpawn(10.0, WaveManager.maxActiveEnemies), isFalse);
      expect(manager.shouldSpawn(10.0, WaveManager.maxActiveEnemies + 1), isFalse);
      expect(manager.shouldSpawn(10.0, WaveManager.maxActiveEnemies - 1), isTrue);
    });

    test('spawns a center-friendly Drone as the opening enemy', () {
      final WaveManager manager = WaveManager(random: math.Random(99));
      final SpawnSpec first = manager.nextEnemySpec();
      expect(first.type, EnemyType.drone);
      expect(first.angle.abs(), lessThanOrEqualTo(16.0));
      expect(first.travelDuration, 8.0);
    });
  });

  group('Wave progression and win condition', () {
    test('advances 1 -> 2 -> 3 and sets allWavesCleared only after Wave 3', () {
      final WaveManager manager = WaveManager(random: math.Random(7));

      for (int wave = 1; wave <= 3; wave++) {
        expect(manager.currentWave, wave);
        expect(manager.allWavesCleared, isFalse);

        final int totalInWave = manager.currentConfig.enemiesToSpawn;
        for (int i = 0; i < totalInWave; i++) {
          expect(manager.shouldSpawn(5.0, 0), isTrue);
          manager.nextEnemySpec();
        }

        // Cannot spawn past wave quota.
        expect(manager.shouldSpawn(5.0, 0), isFalse);

        // Wave must not advance while active enemies remain.
        manager.onEnemyResolved(1);
        expect(manager.currentWave, wave);
        expect(manager.allWavesCleared, isFalse);

        // Resolving final enemy advances wave (or wins after Wave 3).
        manager.onEnemyResolved(0);
      }

      expect(manager.allWavesCleared, isTrue);
    });

    test('reset restores Wave 1 cleanly', () {
      final WaveManager manager = WaveManager(random: math.Random(3));
      for (int i = 0; i < WaveManager.waves[0].enemiesToSpawn; i++) {
        manager.nextEnemySpec();
      }
      manager.onEnemyResolved(0);
      expect(manager.currentWave, 2);

      manager.reset();
      expect(manager.currentWave, 1);
      expect(manager.spawnedInWave, 0);
      expect(manager.allWavesCleared, isFalse);
    });
  });
}
