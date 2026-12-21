import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/duel.dart';

void main() {
  group('1v1 duel body-target HP', () {
    test('body bullet deals 10 damage from 100 HP', () {
      final d = DuelState();
      expect(d.hpOf(1), 100);
      expect(d.applyShot(1, headshot: false), 10);
      expect(d.hpOf(1), 90);
    });

    test('headshot deals 25 damage', () {
      final d = DuelState();
      expect(d.applyShot(1, headshot: true), 25);
      expect(d.hpOf(1), 75);
      expect(d.headshots, 1);
    });

    test('ten body shots kill and count the kill', () {
      final d = DuelState();
      for (var i = 0; i < 9; i++) {
        d.applyShot(0, headshot: false);
      }
      expect(d.hpOf(0), 10);
      expect(d.isKillShot(0, headshot: false), isTrue);
      d.applyShot(0, headshot: false);
      expect(d.kills, 1);
      expect(d.hpOf(0), 100); // respawned for next round
    });

    test('headshot zone is above marker centre', () {
      expect(isHeadshotAim(0.35), isTrue);
      expect(isHeadshotAim(0.5), isFalse);
      expect(isHeadshotAim(0.65), isFalse);
    });
  });
}
