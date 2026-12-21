import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/network/protocol.dart';

void main() {
  group('v5 duel hit registration fix', () {
    test('fallback target: last opponent, else lowest-HP alive opponent', () {
      final d = DuelMatch({0: 'Host', 1: 'Guest', 2: 'Third'});
      expect(pickFallbackTarget(d, 0, -1), 1); // tie HP -> first
      d.applyHit(0, 2, headshot: false); // Third now 90
      expect(pickFallbackTarget(d, 0, -1), 2); // lowest HP
      expect(pickFallbackTarget(d, 0, 1), 1); // last targeted wins
      expect(pickFallbackTarget(d, 1, -1), 2);
      for (var i = 0; i < 9; i++) {
        d.applyHit(0, 2, headshot: false);
      }
      expect(d.player(2)!.alive, isFalse);
      expect(pickFallbackTarget(d, 0, 2), 1); // dead last target skipped
    });

    test('full flow: guest DUEL_HIT claim -> host damage -> DUEL_STATE HP 90',
        () {
      // Guest claim passes protocol validation for every legit id.
      for (var target = 0; target <= 3; target++) {
        expect(
            validGuest({
              'type': 'DUEL_HIT',
              'targetId': target,
              'headshot': false,
              'shotSeq': 1,
            }),
            isTrue,
            reason: 'targetId $target must be accepted');
      }
      // Host applies the claim.
      final host = DuelMatch({0: 'Host', 1: 'Guest'});
      final result = host.applyHit(1, 0, headshot: false);
      expect(result.accepted, isTrue);
      expect(result.damage, 10);
      expect(host.player(0)!.hp, 90);
      // Broadcast state mirrors on the victim/shooter phones.
      final fields = host.toMessageFields(0);
      final mirror = DuelMatch.fromMessage(fields, {0: 'Host', 1: 'Guest'});
      expect(mirror.player(0)!.hp, 90);
      expect(mirror.lastShooter, 1);
      expect(mirror.lastTarget, 0);
      expect(mirror.lastDamage, 10);
      // Ten body hits kill, round winner declared.
      DuelHitResult last = result;
      for (var i = 0; i < 9; i++) {
        last = host.applyHit(1, 0, headshot: false);
      }
      expect(last.eliminated, isTrue);
      expect(host.player(0)!.hp, 0);
      expect(host.phase, DuelPhase.roundOver);
      expect(host.roundWinner, 1);
    });
  });
}
