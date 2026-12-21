import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/network/protocol.dart';

void main() {
  group('Room duel FFA match (2-4 players)', () {
    test('body 10 / headshot 25 damage, self and dead cannot shoot', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C'});
      expect(d.applyHit(0, 1, headshot: false).damage, 10);
      expect(d.player(1)!.hp, 90);
      expect(d.applyHit(0, 1, headshot: true).damage, 25);
      expect(d.player(1)!.hp, 65);
      expect(d.applyHit(0, 0, headshot: false).accepted, isFalse);
      expect(d.applyHit(9, 1, headshot: false).accepted, isFalse);
    });

    test('elimination, last alive wins round, next round resets HP', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C'});
      for (var i = 0; i < 4; i++) {
        d.applyHit(0, 1, headshot: true);
      }
      expect(d.player(1)!.alive, isFalse);
      expect(d.player(0)!.kills, 1);
      expect(d.phase, DuelPhase.fighting); // C still alive
      expect(d.applyHit(1, 0, headshot: false).accepted, isFalse);
      DuelHitResult last = const DuelHitResult(accepted: false);
      for (var i = 0; i < 4; i++) {
        last = d.applyHit(2, 0, headshot: true);
      }
      expect(last.eliminated, isTrue);
      expect(last.roundWinner, 2);
      expect(d.phase, DuelPhase.roundOver);
      expect(d.player(2)!.roundWins, 1);
      expect(d.nextRound(), isTrue);
      expect(d.round, 2);
      expect(d.players.values.every((p) => p.alive && p.hp == 100), isTrue);
    });

    test('first to 3 round wins takes the match', () {
      final d = DuelMatch({0: 'A', 1: 'B'});
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 4; i++) {
          d.applyHit(0, 1, headshot: true);
        }
        if (round < 2) {
          expect(d.phase, DuelPhase.roundOver);
          expect(d.nextRound(), isTrue);
        }
      }
      expect(d.phase, DuelPhase.matchOver);
      expect(d.matchWinner, 0);
      expect(d.player(0)!.roundWins, 3);
      expect(d.nextRound(), isFalse);
    });

    test('snapshot round-trips through wire fields', () {
      final d = DuelMatch({0: 'A', 1: 'B'});
      d.applyHit(0, 1, headshot: false);
      final m = d.toMessageFields(0);
      final back = DuelMatch.fromMessage(m, {0: 'A', 1: 'B'});
      expect(back.player(1)!.hp, 90);
      expect(back.lastShooter, 0);
      expect(back.lastDamage, 10);
    });
  });

  group('Duel protocol validation', () {
    test('DUEL_HIT guest message bounds', () {
      expect(
          validGuest({'type': 'DUEL_HIT', 'targetId': 2, 'headshot': true, 'shotSeq': 1}),
          isTrue);
      expect(
          validGuest({'type': 'DUEL_HIT', 'targetId': 4, 'headshot': true, 'shotSeq': 1}),
          isFalse);
      expect(
          validGuest({'type': 'DUEL_HIT', 'targetId': 2, 'headshot': 'yes', 'shotSeq': 1}),
          isFalse);
    });

    test('DUEL_STATE host message bounds', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C', 3: 'D'});
      final m = <String, dynamic>{
        'v': 1,
        'roomId': 'x' * 24,
        'type': 'DUEL_STATE',
        'matchId': 1,
        'seq': 1,
        ...d.toMessageFields(0),
      };
      expect(validHost(m), isTrue);
      expect(validHost({...m, 'phase': 9}), isFalse);
      expect(
          validHost({
            ...m,
            'players': [
              [0, 101, 1, 0, 0, 0],
              [1, 100, 1, 0, 0, 0]
            ]
          }),
          isFalse);
      expect(
          validHost({
            ...m,
            'players': [
              [0, 100, 1, 0, 0, 0],
              [0, 100, 1, 0, 0, 0]
            ]
          }),
          isFalse);
    });
  });
}
