import 'dart:math' as math;

import 'enemy.dart';

/// Spawn parameters describing a single wave.
class WaveConfig {
  const WaveConfig({
    required this.waveNumber,
    required this.travelDuration,
    required this.enemiesToSpawn,
    required this.spawnInterval,
    required this.tankChance,
  });

  final int waveNumber;
  final double travelDuration;
  final int enemiesToSpawn;
  final double spawnInterval;
  final double tankChance;
}

/// Blueprint for a newly spawned enemy returned by [WaveManager].
class SpawnSpec {
  const SpawnSpec({
    required this.type,
    required this.angle,
    required this.travelDuration,
  });

  final EnemyType type;
  final double angle;
  final double travelDuration;
}

/// Manages the 3-wave progression, spawn cadence, speed scaling, and win state.
class WaveManager {
  WaveManager({
    math.Random? random,
  }) : _random = random ?? math.Random();

  static const int totalWaves = 3;
  static const int maxActiveEnemies = 6;

  static const List<WaveConfig> waves = <WaveConfig>[
    WaveConfig(
      waveNumber: 1,
      travelDuration: 8.0,
      enemiesToSpawn: 6,
      spawnInterval: 1.75,
      tankChance: 0.25,
    ),
    WaveConfig(
      waveNumber: 2,
      travelDuration: 6.5,
      enemiesToSpawn: 8,
      spawnInterval: 1.35,
      tankChance: 0.40,
    ),
    WaveConfig(
      waveNumber: 3,
      travelDuration: 5.0,
      enemiesToSpawn: 10,
      spawnInterval: 1.05,
      tankChance: 0.55,
    ),
  ];

  final math.Random _random;

  int _waveIndex = 0;
  int _spawnedInWave = 0;
  double _spawnTimer = 0.4;
  bool _allWavesCleared = false;

  int get currentWave => waves[_waveIndex].waveNumber;
  WaveConfig get currentConfig => waves[_waveIndex];
  int get spawnedInWave => _spawnedInWave;
  bool get allWavesCleared => _allWavesCleared;
  bool get hasMoreSpawnsInWave => _spawnedInWave < currentConfig.enemiesToSpawn;

  /// Resets wave progression back to Wave 1 for a fresh match.
  void reset() {
    _waveIndex = 0;
    _spawnedInWave = 0;
    _spawnTimer = 0.4;
    _allWavesCleared = false;
  }

  /// Advances spawn timer and returns `true` when an enemy should spawn now.
  bool shouldSpawn(double dt, int activeCount) {
    if (_allWavesCleared ||
        !hasMoreSpawnsInWave ||
        activeCount >= maxActiveEnemies) {
      return false;
    }
    _spawnTimer -= dt;
    if (_spawnTimer <= 0.0) {
      return true;
    }
    return false;
  }

  /// Generates the next enemy spawn spec and resets the cadence timer.
  SpawnSpec nextEnemySpec() {
    final WaveConfig cfg = currentConfig;
    final bool isFirstOpeningShot = _waveIndex == 0 && _spawnedInWave == 0;

    final EnemyType type = isFirstOpeningShot
        ? EnemyType.drone
        : (_random.nextDouble() < cfg.tankChance
            ? EnemyType.tank
            : EnemyType.drone);

    // Keep the very first target near center so new players land a fast hit.
    final double angle = isFirstOpeningShot
        ? (_random.nextDouble() * 32.0 - 16.0)
        : (_random.nextDouble() * 220.0 - 110.0);

    _spawnedInWave += 1;
    _spawnTimer = cfg.spawnInterval;

    return SpawnSpec(
      type: type,
      angle: angle,
      travelDuration: cfg.travelDuration,
    );
  }

  /// Call whenever an enemy is destroyed or hits the base.
  ///
  /// Advances to the next wave when the current wave is drained, or marks
  /// [allWavesCleared] once Wave 3 finishes.
  void onEnemyResolved(int activeCountAfterResolve) {
    if (_allWavesCleared) return;
    if (hasMoreSpawnsInWave || activeCountAfterResolve > 0) return;

    if (_waveIndex + 1 < totalWaves) {
      _waveIndex += 1;
      _spawnedInWave = 0;
      _spawnTimer = 1.2;
    } else {
      _allWavesCleared = true;
    }
  }
}
