import 'balance.dart';
import 'dart:math';
import 'aim_math.dart';
import 'cover.dart';
import 'enemy.dart';
import 'model_geometry.dart';
import 'wave_manager.dart';

/// Retains fractional ticks. Backlog is drained in bounded batches.
class FixedClock {
  FixedClock(this.now);
  final int Function() now;
  int? _last;
  int _scaled = 0;
  void reset() {
    _last = now();
    _scaled = 0;
  }

  void pump(void Function() step) {
    final time = now();
    _scaled += (time - (_last ?? time)) * 30;
    _last = time;
    for (var i = 0; i < 30 && _scaled >= 1000000; i++) {
      _scaled -= 1000000;
      step();
    }
  }
}

class Arena {
  final enemies = List.generate(6, (_) => Enemy(), growable: false);
  int tick = 0,
      hp = 100,
      score = 0,
      wave = 1,
      kills = 0,
      left = 0,
      shieldUntil = 0;
  bool ended = false;
  int nextWave = 0;
  final marks = List.filled(4, 0), markEnd = List.filled(4, 0);
  Enemy? get carrier {
    for (final e in enemies) {
      if (e.active && e.type == EnemyType.carrier) return e;
    }
    return null;
  }

  int get count => enemies.where((e) => e.active).length;
  bool get protected => tick < shieldUntil;
  Enemy? find(int id) {
    for (final e in enemies) {
      if (e.active && e.id == id) return e;
    }
    return null;
  }
}

class Simulation extends Arena {
  Simulation(
      {required int seed,
      this.practice = false,
      this.squad = false,
      this.activePlayers = 2,
      this.cover})
      : random = Random(seed) {
    waves = WaveManager(random: random);
    if (squad) _startWave();
  }
  final Random random;
  late final WaveManager waves;
  final bool practice, squad;
  final CoverManager? cover;
  int activePlayers;
  final stats = List.generate(4, (_) => Stats());
  final markReady = List.filled(4, 0);
  late List<EnemyType> queue;
  int nextSpawn = 0, wavePlayers = 0;
  int resolve(int actor, Enemy? e) {
    final player = stats[actor];
    player.shots++;
    if (e == null || !e.active) return 0;
    player.hits++;
    e.contributors |= 1 << actor;
    if (e.armored) {
      if (e.first < 0) e.first = actor;
      e.armorHits[actor]++;
      e.recent[actor] = tick;
      var combo = false;
      for (var i = 0; i < 4; i++) {
        if (i != actor && tick - e.recent[i] <= 60) combo = true;
      }
      if (combo || e.armorHits[actor] >= 4) {
        e.armored = false;
        e.first = -1;
        player.breaks++;
        if (combo) score += 5;
        if (e.type == EnemyType.carrier) {
          e.restore = tick + 150;
          if (e.pulse - tick <= 60) e.pulse += 240;
        }
        effect?.call('break', actor, e);
      } else {
        effect?.call('armor', actor, e);
      }
      return 0;
    }
    final reward = e.applyHit();
    if (reward > 0) {
      score += reward;
      kills++;
      player.kills++;
      for (var i = 0; i < 4; i++) {
        if (i != actor && (e.contributors & (1 << i)) != 0) stats[i].assists++;
      }
    }
    effect?.call(reward > 0 ? 'kill' : 'hit', actor, e);
    return 1;
  }

  void mark(int actor, int id) {
    if (tick < markReady[actor] || find(id) == null) return;
    marks[actor] = id;
    markReady[actor] = tick + 60;
    markEnd[actor] = tick + 90;
  }

  int _lastWaveEmitted = 1;
  void _startWave() {
    wavePlayers = activePlayers;
    queue = squadWave(wave, wavePlayers);
    nextWave = 0;
    nextSpawn = tick;
    _spawn();
    left = count + queue.length;
    _lastWaveEmitted = wave;
    effect?.call('wave_start', 0, null);
  }

  void _spawn() {
    if (queue.isEmpty || count >= 6 || tick < nextSpawn) return;
    final kind = queue.first;
    for (var attempt = 0; attempt < 24; attempt++) {
      final yaw = _serial == 0 ? 0.0 : random.nextDouble() * 90 - 45;
      final height = _serial == 0 ? 0.0 : random.nextDouble() * 20 - 10;
      if (enemies.any((e) =>
          e.active &&
          (e.angle - yaw).abs() < 12 &&
          (e.pitch - height).abs() < 10)) {
        continue;
      }
      final flight = durationTicks(kind, wave);
      final e = enemies.firstWhere((e) => !e.active)
        ..reset(
            type: kind,
            angle: yaw,
            pitch: height,
            id: ++_serial,
            travelDuration: flight / 30);
      e.flight = flight;
      if (kind == EnemyType.tank || kind == EnemyType.carrier) {
        e.reform();
        e.hp = e.maxHp = kind == EnemyType.tank ? 4 : 8 + 4 * wavePlayers;
        if (kind == EnemyType.carrier) {
          e.pulse = tick + 240;
          e.progress = .5;
        }
      }
      queue.removeAt(0);
      nextSpawn = tick + (wave == 2 ? 48 : 60);
      return;
    }
  }

  void _impact(Enemy e) {
    if (protected) return;
    hp = max(0, hp - e.type.baseDamage);
    effect?.call('impact', 0, e);
  }

  void _squadStep() {
    if (nextWave > 0) {
      if (tick >= nextWave) {
        wave++;
        _startWave();
      }
      return;
    }
    for (final e in enemies) {
      if (!e.active) continue;
      e.age++;
      if (e.type == EnemyType.carrier) {
        if (e.restore != 0 && tick >= e.restore) e.reform();
        if (e.pulse - tick == 30) {
          effect?.call('enemy_fire_carrier', 0, e);
        }
        if (tick >= e.pulse) {
          _impact(e);
          e.pulse += 240;
        }
        continue;
      }
      if (e.type == EnemyType.interceptor) {
        e.angle = e.origin + sin(e.age * pi / 90) * 5;
      }
      e.progress = e.age / e.flight;
      if (e.progress >= 0.28 && e.progress < 0.92 && (e.age + e.id * 17) % 75 == 0) {
        effect?.call(
            e.type == EnemyType.tank ? 'enemy_fire_tank' : 'enemy_fire_drone',
            0,
            e);
      }
      if (e.age >= e.flight) {
        _impact(e);
        e.deactivate();
      }
    }
    for (var i = 0; i < 4; i++) {
      if (tick >= markEnd[i] || find(marks[i]) == null) marks[i] = 0;
    }
    if (hp <= 0) {
      ended = true;
      return;
    }
    _spawn();
    left = count + queue.length;
    if (left == 0) {
      if (wave == 3) {
        ended = true;
      } else {
        nextWave = tick + 180;
      }
    }
  }

  int _serial = 0;
  void Function(String effect, int actor, Enemy? target)? effect;
  void step() {
    if (ended) return;
    tick++;
    if (squad) {
      _squadStep();
      return;
    }
    if (practice) {
      if (tick >= 600) {
        ended = true;
        return;
      }
      if (count == 0) {
        enemies.first.reset(
            type: EnemyType.drone,
            angle: _serial == 0 ? 0 : random.nextDouble() * 44 - 22,
            travelDuration: 30,
            id: ++_serial,
            pitch: _serial == 1 ? 0 : random.nextDouble() * 16 - 8);
      }
      left = ((600 - tick) / 30).ceil();
      return;
    }
    if (waves.shouldSpawn(1 / 30, count)) {
      final spec = waves.nextEnemySpec();
      enemies.firstWhere((e) => !e.active).reset(
          type: spec.type,
          angle: spec.angle,
          travelDuration: spec.travelDuration,
          id: ++_serial,
          pitch: spec.type == EnemyType.tank ? -4 : 4);
    }
    for (final e in enemies) {
      if (!e.active) continue;
      if (e.progress >= 0.28 &&
          e.progress < 0.92 &&
          (tick + e.id * 19) % 75 == 0) {
        effect?.call(
            e.type == EnemyType.tank ? 'enemy_fire_tank' : 'enemy_fire_drone',
            0,
            e);
      }
      if (protected || !e.update(1 / 30)) continue;
      hp = max(0, hp - e.type.baseDamage);
      effect?.call('impact', 0, e);
      e.deactivate();
      waves.onEnemyResolved(count);
      if (hp == 0) break;
    }
    _check();
  }

  void _check() {
    wave = waves.currentWave;
    if (wave != _lastWaveEmitted && !ended) {
      _lastWaveEmitted = wave;
      effect?.call('wave_start', 0, null);
    }
    left = waves.currentConfig.enemiesToSpawn - waves.spawnedInWave + count;
    ended = hp == 0 || waves.allWavesCleared;
  }

  void fire(double yaw, double pitch, {int damage = 1}) {
    if (ended) return;
    final e = choose(enemies, yaw, pitch);
    if (e == null) return;
    if (cover != null) {
      final ray = centerRay(yaw, pitch);
      final targetHit = firstModelHit(
        ray,
        [(e.id, e.modelName, enemyOrigin(e.angle, e.pitch, e.progress))],
      );
      if (targetHit != null && cover!.isBlocked(ray, targetHit.$2)) {
        effect?.call('armor', 0, e);
        return;
      }
    }
    var reward = 0;
    for (int i = 0; i < damage && e.active; i++) {
      reward = e.applyHit();
      if (reward > 0) break;
    }
    effect?.call(reward > 0 ? 'kill' : 'hit', 0, e);
    if (reward == 0) return;
    kills++;
    score += reward;
    if (!practice) {
      waves.onEnemyResolved(count);
      _check();
    }
  }

  bool shield({int actor = 0}) {
    if (ended || shieldUntil > 0 || practice) return false;
    shieldUntil = tick + 120;
    effect?.call('shield', actor, null);
    return true;
  }
}

abstract interface class MatchPort {
  Arena get view;
  void interpolate();
  void fire(double yaw, double pitch);
  void shield();
  void mark(int id);
  set feedback(void Function(String, double, double)? callback);
  String get connection;
  bool get paused;
}
