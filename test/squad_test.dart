import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/balance.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/simulation.dart';

Simulation setup({bool boss = false}) {
  final w = Simulation(seed: 5, squad: true)..wave = 3;
  w.queue.clear();
  final e = w.enemies.first;
  e.type = boss ? EnemyType.carrier : EnemyType.tank;
  e.hp = e.maxHp = boss ? 16 : 4;
  e.reform();
  e.pulse = 240;
  e.flight = 330;
  return w;
}

void steps(Simulation s, int n) {
  for (var i = 0; i < n; i++) {
    s.step();
  }
}

void main() {
  for (var n = 1; n <= 4; n++) {
    test('wave totals and deterministic win with $n active', () {
      expect(squadWave(1, n).length, 4 + 2 * n);
      expect(squadWave(2, n).length, 4 + 4 * n);
      expect(squadWave(3, n).length, 1 + 3 * n);
      final w = Simulation(seed: 7, squad: true, activePlayers: n);
      expect(w.enemies.first.angle, 0);
      steps(w, 59);
      expect(w.count, 1);
      var high = 0;
      for (var i = 0; i < 6000 && !w.ended; i++) {
        if (i % 10 == 0) {
          for (var actor = 0; actor < n; actor++) {
            if (w.count > 0) {
              w.resolve(actor, w.enemies.firstWhere((e) => e.active));
            }
          }
        }
        w.step();
        if (w.count > high) high = w.count;
      }
      expect(high, lessThanOrEqualTo(6));
      expect(w.ended, isTrue);
      expect(w.hp, greaterThan(0));
      expect(w.wave, 3);
      expect(w.kills, 9 + 9 * n);
    });
  }
  test('six slots including boss, deferred spawn, disconnect changes next wave',
      () {
    final w = setup(boss: true);
    w.queue.add(EnemyType.drone);
    for (var i = 1; i < 6; i++) {
      w.enemies[i]
        ..reset(type: EnemyType.drone, id: i + 1, angle: 140, travelDuration: 9)
        ..flight = 270;
    }
    steps(w, 61);
    expect(w.queue.length, 1);
    w.enemies.last.deactivate();
    w.step();
    expect(w.count, 6);
    expect(w.queue, isEmpty);
    expect(w.ended, isFalse);
    final s = Simulation(seed: 8, squad: true);
    s.queue.clear();
    s.enemies.first.deactivate();
    s.step();
    s.activePlayers = 1;
    steps(s, 179);
    expect(s.wave, 1);
    s.step();
    expect(s.wave, 2);
    expect(s.left, 8);
  });
  test('two seconds inclusive, outside window and individual fallback', () {
    final w = setup();
    final e = w.enemies.first;
    w.resolve(0, e);
    steps(w, 60);
    w.resolve(1, e);
    expect(w.score, 5);
    expect(e.hp, 4);
    expect(e.armored, isFalse);
    for (var i = 0; i < 4; i++) {
      w.resolve(0, e);
    }
    expect(w.stats[1].assists, 1);
    expect(w.stats[0].kills, 1);
    expect(w.stats[2].accuracy, 0);
    expect(w.score, 35);
    final s = setup();
    final t = s.enemies.first;
    s.resolve(0, t);
    steps(s, 61);
    s.resolve(1, t);
    expect(t.armored, isTrue);
    s.resolve(1, t);
    s.resolve(1, t);
    expect(t.armored, isTrue);
    s.resolve(1, t);
    expect(t.armored, isFalse);
    expect(s.score, 0);
  });
  test('warning cancelled, armor cycle reset, contributions retained', () {
    final w = setup(boss: true);
    final e = w.enemies.first;
    steps(w, 180);
    w.resolve(0, e);
    w.resolve(1, e);
    expect(e.pulse, 480);
    steps(w, 149);
    expect(w.hp, 100);
    expect(e.armored, isFalse);
    w.step();
    expect(e.armored, isTrue);
    expect(e.first, -1);
    expect(e.segments, 4);
    for (var i = 0; i < 4; i++) {
      w.resolve(0, e);
    }
    expect(w.score, 5);
    steps(w, 150);
    expect(w.hp, 88);
    for (var i = 0; i < 20; i++) {
      w.resolve(0, e);
    }
    expect(w.stats[1].assists, 1);
  });
  test(
      'mark cooldown, expiry, shield collision, protected impacts and defeat priority',
      () {
    final w = setup();
    final e = w.enemies.first;
    w.mark(0, e.id);
    steps(w, 59);
    w.mark(0, e.id);
    expect(w.markEnd[0], 90);
    steps(w, 31);
    expect(w.marks[0], 0);
    expect(w.shield(), isTrue);
    expect(w.shield(actor: 1), isFalse);
    steps(w, 120);
    expect(w.protected, isFalse);
    w.hp = 25;
    e.age = 329;
    w.step();
    expect(w.hp, 0);
    expect(w.ended, isTrue);
    expect(w.kills, 0);
    final s = setup();
    s.enemies.first.age = 329;
    s.shield();
    s.step();
    expect(s.count, 0);
    expect(s.hp, 100);
    final loss = Simulation(seed: 42, squad: true);
    steps(loss, 5000);
    expect(loss.hp, 0);
  });
}
