import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/blaster.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/game/heading_targeting.dart';
import 'package:tabletop_siege/network/host.dart';
import 'package:tabletop_siege/network/protocol.dart';

void main() {
  group('Heading cone targeting', () {
    test('facing opponent hits, aiming away misses', () {
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: 0, calibrated: true, sampleAgeMs: 0)
              .outcome,
          HeadingShotOutcome.coneHit);
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: 39, calibrated: true, sampleAgeMs: 100)
              .isHit,
          isTrue);
      final miss = evaluateHeadingShot(
          aimHeadingDeg: 120, calibrated: true, sampleAgeMs: 0);
      expect(miss.outcome, HeadingShotOutcome.coneMiss);
      expect(miss.errorDeg, 120);
    });

    test('wrap-around angles: 179 vs -179 is a 2 degree error', () {
      final r = evaluateHeadingShot(
          aimHeadingDeg: 179,
          targetDirectionDeg: -179,
          calibrated: true,
          sampleAgeMs: 0);
      expect(r.isHit, isTrue);
      expect(r.errorDeg, closeTo(2, 0.001));
      // Aiming backwards from a wrap edge still misses.
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: -170,
                  targetDirectionDeg: 10,
                  calibrated: true,
                  sampleAgeMs: 0)
              .isHit,
          isFalse);
    });

    test('fallback: uncalibrated / missing / stale heading still hits (v5)',
        () {
      for (final r in [
        evaluateHeadingShot(
            aimHeadingDeg: 170, calibrated: false, sampleAgeMs: 0),
        evaluateHeadingShot(
            aimHeadingDeg: null, calibrated: true, sampleAgeMs: 0),
        evaluateHeadingShot(
            aimHeadingDeg: 170, calibrated: true, sampleAgeMs: null),
        evaluateHeadingShot(
            aimHeadingDeg: 170, calibrated: true, sampleAgeMs: 99999),
        evaluateHeadingShot(
            aimHeadingDeg: double.nan, calibrated: true, sampleAgeMs: 0),
      ]) {
        expect(r.outcome, HeadingShotOutcome.fallbackHit);
        expect(r.isHit, isTrue);
      }
    });

    test('relative bearings around the circle', () {
      expect(relativeBearingDeg(0, 1, 2), closeTo(0, 0.001)); // 1v1 ahead
      expect(relativeBearingDeg(0, 2, 4), closeTo(0, 0.001)); // opposite
      expect(relativeBearingDeg(0, 1, 4).abs(), closeTo(45, 0.001));
      expect(relativeBearingDeg(0, 3, 4).abs(), closeTo(45, 0.001));
      expect(relativeBearingDeg(0, 1, 4),
          -relativeBearingDeg(0, 3, 4)); // neighbours on opposite sides
      expect(relativeBearingDeg(0, 1, 3).abs(), closeTo(30, 0.001));
    });

    test('damage direction relative to victim aim', () {
      expect(
          damageDirectionDeg(
              victimAimDeg: 0, shooterBearingDeg: 0, victimCalibrated: true),
          0);
      expect(
          damageDirectionDeg(
              victimAimDeg: 90, shooterBearingDeg: 0, victimCalibrated: true),
          -90);
      expect(
          damageDirectionDeg(
              victimAimDeg: null,
              shooterBearingDeg: 45,
              victimCalibrated: false),
          0); // generic ahead fallback
    });
  });

  group('Guns', () {
    test('distinct stats, no one-shot body kills', () {
      expect(BlasterType.pistol.duelDamage, 10);
      expect(BlasterType.smg.duelDamage, 6);
      expect(BlasterType.sniper.duelDamage, 34);
      for (final b in BlasterType.values) {
        expect(b.duelDamage, lessThan(100), reason: '${b.label} body');
        expect(b.magazineSize, greaterThan(0));
        expect(b.reloadMs, greaterThan(0));
      }
      // Only sniper headshot one-shots.
      expect(BlasterType.sniper.headshotDamage, 100);
      for (final b in BlasterType.values) {
        if (b != BlasterType.sniper) {
          expect(b.headshotDamage, lessThan(100), reason: b.label);
        }
      }
      expect(BlasterType.smg.cooldownMs,
          lessThan(BlasterType.pistol.cooldownMs));
      expect(BlasterType.sniper.cooldownMs,
          greaterThan(BlasterType.shotgun.cooldownMs));
    });

    test('shotgun close-range spread falloff', () {
      const sg = BlasterType.shotgun;
      expect(sg.duelDamageAt(headshot: false, distanceMeters: 1.5), 24);
      expect(sg.duelDamageAt(headshot: false, distanceMeters: 3), 16);
      expect(sg.duelDamageAt(headshot: false, distanceMeters: 8), 10);
      expect(sg.duelDamageAt(headshot: false), 16); // unknown = mid
      expect(sg.duelDamageAt(headshot: true, distanceMeters: 1.5), 24);
    });

    test('legacy v5 gun names map to v6 guns', () {
      expect(BlasterType.fromName('m416Pulse'), BlasterType.pistol);
      expect(BlasterType.fromName('viperBurst'), BlasterType.sniper);
      expect(BlasterType.fromName('scatterArc'), BlasterType.shotgun);
      expect(BlasterType.fromName(null), BlasterType.pistol);
    });

    test('gun damage flows through DuelMatch', () {
      final d = DuelMatch({0: 'A', 1: 'B'});
      final r = d.applyHit(0, 1,
          headshot: false,
          damageOverride: BlasterType.sniper.duelDamageAt(headshot: false));
      expect(r.damage, 34);
      expect(d.player(1)!.hp, 66);
      final kill = d.applyHit(0, 1,
          headshot: true,
          damageOverride: BlasterType.sniper.duelDamageAt(headshot: true));
      expect(kill.eliminated, isTrue);
      expect(d.phase, DuelPhase.roundOver);
    });
  });

  group('Teams 2v2', () {
    DuelMatch teamGame() => DuelMatch(
        {0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'},
        teams: {0: 0, 1: 1, 2: 0, 3: 1});

    test('friendly fire is rejected, enemy fire works', () {
      final d = teamGame();
      expect(d.teamMode, isTrue);
      expect(d.applyHit(0, 2, headshot: false).accepted, isFalse);
      expect(d.player(2)!.hp, 100);
      expect(d.applyHit(0, 1, headshot: false).accepted, isTrue);
      expect(d.player(1)!.hp, 90);
    });

    test('round ends only when a whole team is eliminated', () {
      final d = teamGame();
      for (var i = 0; i < 4; i++) {
        d.applyHit(0, 1, headshot: true); // B1 down
      }
      expect(d.player(1)!.alive, isFalse);
      expect(d.phase, DuelPhase.fighting); // B2 still alive
      DuelHitResult last = const DuelHitResult(accepted: false);
      for (var i = 0; i < 4; i++) {
        last = d.applyHit(2, 3, headshot: true); // B2 down
      }
      expect(last.eliminated, isTrue);
      expect(d.phase, DuelPhase.roundOver);
      expect(d.roundWinnerTeam, 0); // ALPHA
      expect(d.teamRoundWins, [1, 0]);
    });

    test('fallback target never picks a teammate', () {
      final d = teamGame();
      d.player(2)!.hp = 10; // teammate lowest HP must be skipped
      final t = pickFallbackTarget(d, 0, -1);
      expect(t, isNot(2));
      expect(d.player(t!)!.team, 1);
    });

    test('team match win at 3 round wins + wire round-trip', () {
      final d = teamGame();
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 4; i++) {
          d.applyHit(0, 1, headshot: true);
          d.applyHit(0, 3, headshot: true);
        }
        if (round < 2) expect(d.nextRound(), isTrue);
      }
      expect(d.phase, DuelPhase.matchOver);
      expect(d.matchWinnerTeam, 0);
      final back = DuelMatch.fromMessage(
          d.toMessageFields(0), {0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'});
      expect(back.teamMode, isTrue);
      expect(back.teamRoundWins, [3, 0]);
      expect(back.player(1)!.team, 1);
    });
  });

  group('Round timer', () {
    test('clock format and time-left math', () {
      expect(formatClock(0), '0:00');
      expect(formatClock(65), '1:05');
      expect(formatClock(120), '2:00');
      expect(formatClock(-5), '0:00');
      expect(roundTimeLeftSec(1000, 1000), 120);
      expect(roundTimeLeftSec(1000, 61000), 60);
      expect(roundTimeLeftSec(1000, 999999), 0);
    });

    test('timeout: highest HP wins round (FFA and team)', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C'});
      d.applyHit(0, 1, headshot: false);
      d.applyHit(0, 2, headshot: true);
      expect(d.timeoutRound(), isTrue);
      expect(d.roundWinner, 0);
      expect(d.phase, DuelPhase.roundOver);
      expect(d.timeoutRound(), isFalse); // not fighting anymore

      final t = DuelMatch({0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'},
          teams: {0: 0, 1: 1, 2: 0, 3: 1});
      t.applyHit(1, 0, headshot: true);
      t.applyHit(1, 0, headshot: true); // ALPHA total HP now lower
      expect(t.timeoutRound(), isTrue);
      expect(t.roundWinnerTeam, 1); // BRAVO
    });
  });

  group('Protocol v6 fields', () {
    test('DUEL_HIT heading/blaster bounds + HEADING message', () {
      Map<String, dynamic> hit(Map<String, dynamic> extra) => {
            'type': 'DUEL_HIT',
            'targetId': 1,
            'headshot': false,
            'shotSeq': 1,
            ...extra,
          };
      expect(validGuest(hit({})), isTrue); // v5 shape still valid
      expect(
          validGuest(hit({
            'heading': -179.5,
            'calibrated': true,
            'blaster': 3,
            'distCm': 250,
            'aimHeld': true,
            'markerLock': false,
          })),
          isTrue);
      expect(validGuest(hit({'heading': 181})), isFalse);
      expect(validGuest(hit({'heading': double.nan})), isFalse);
      expect(validGuest(hit({'blaster': 4})), isFalse);
      expect(validGuest(hit({'distCm': 99999})), isFalse);
      expect(validGuest(hit({'calibrated': 'yes'})), isFalse);
      expect(
          validGuest(
              {'type': 'HEADING', 'heading': 45, 'calibrated': true}),
          isTrue);
      expect(
          validGuest(
              {'type': 'HEADING', 'heading': 999, 'calibrated': true}),
          isFalse);
      expect(validGuest({'type': 'HEADING', 'heading': 0}), isFalse);
    });

    test('DUEL_STATE v6 fields validated, old shape still valid', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C', 3: 'D'},
          teams: {0: 0, 1: 1, 2: 0, 3: 1});
      d.applyHit(0, 1, headshot: false, shotHeadingDeg: 12);
      d.recordMiss(1, 0);
      final m = <String, dynamic>{
        'v': 1,
        'roomId': 'x' * 24,
        'type': 'DUEL_STATE',
        'matchId': 1,
        'seq': 1,
        ...d.toMessageFields(0),
      };
      expect(validHost(m), isTrue);
      expect(validHost({...m, 'timeLeftSec': 121}), isFalse);
      expect(validHost({...m, 'lastShotHeadingDeg': 500}), isFalse);
      expect(validHost({...m, 'teamWins': [1]}), isFalse);
      expect(validHost({...m, 'roundWinnerTeam': 5}), isFalse);
    });
  });

  group('Simulated duels 2-4 players', () {
    test('2P heading duel: miss away, hit facing, round + match', () {
      final d = DuelMatch({0: 'Host', 1: 'Guest'});
      // Guest calibrated, aiming 150 deg away: cone miss, no damage.
      final miss = evaluateHeadingShot(
          aimHeadingDeg: 150,
          targetDirectionDeg: relativeBearingDeg(1, 0, 2),
          calibrated: true,
          sampleAgeMs: 0);
      expect(miss.isHit, isFalse);
      d.recordMiss(1, 0);
      expect(d.player(0)!.hp, 100);
      expect(d.missSeq, 1);
      // Facing: pistol hits land 10 at a time.
      for (var round = 0; round < 3; round++) {
        for (var i = 0; i < 10; i++) {
          final v = evaluateHeadingShot(
              aimHeadingDeg: 5,
              targetDirectionDeg: relativeBearingDeg(0, 1, 2),
              calibrated: true,
              sampleAgeMs: 0);
          expect(v.isHit, isTrue);
          d.applyHit(0, 1,
              headshot: false,
              damageOverride:
                  BlasterType.pistol.duelDamageAt(headshot: false));
        }
        if (round < 2) expect(d.nextRound(), isTrue);
      }
      expect(d.phase, DuelPhase.matchOver);
      expect(d.matchWinner, 0);
    });

    test('4P: side player needs a turn; opposite is straight ahead', () {
      // Player 0 vs neighbour 1 (bearing 45): facing centre misses with
      // pistol cone 40, hits after turning toward them or with shotgun.
      final bearing = relativeBearingDeg(0, 1, 4);
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: 0,
                  targetDirectionDeg: bearing,
                  calibrated: true,
                  sampleAgeMs: 0)
              .isHit,
          isFalse);
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: bearing,
                  targetDirectionDeg: bearing,
                  calibrated: true,
                  sampleAgeMs: 0)
              .isHit,
          isTrue);
      expect(
          evaluateHeadingShot(
                  aimHeadingDeg: 0,
                  targetDirectionDeg: bearing,
                  coneDeg:
                      defaultConeDeg + BlasterType.shotgun.hitBonusDegrees,
                  calibrated: true,
                  sampleAgeMs: 0)
              .isHit,
          isTrue);
      expect(relativeBearingDeg(0, 2, 4), closeTo(0, 0.001));
    });

    test('3P FFA still last-alive-wins', () {
      final d = DuelMatch({0: 'A', 1: 'B', 2: 'C'});
      expect(d.teamMode, isFalse);
      for (var i = 0; i < 4; i++) {
        d.applyHit(0, 1, headshot: true);
      }
      expect(d.phase, DuelPhase.fighting);
      for (var i = 0; i < 4; i++) {
        d.applyHit(0, 2, headshot: true);
      }
      expect(d.phase, DuelPhase.roundOver);
      expect(d.roundWinner, 0);
    });
  });
  hostTests();
}

void hostTests() {
  group('Host authoritative duel (cone/gun/teams)', () {
    test('calibrated miss, facing hit, uncalibrated fallback, sniper dmg',
        () async {
      var now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await Host.open(InternetAddress.loopbackIPv4, 'Host', 0,
          sent.add, (_) async => true,
          port: 0, now: () => now, automatic: false, duel: true);
      addTearDown(host.close);
      host.players[1] = Player(1, 'Guest', 0);
      host.locked = true;
      host.match = 1;
      host.begin();
      expect(host.duelMatch, isNotNull);
      Map<String, dynamic> hit(Map<String, dynamic> extra) => {
            'v': 1,
            'roomId': host.room,
            'type': 'DUEL_HIT',
            'matchId': 1,
            'seq': 0,
            'targetId': 0,
            'headshot': false,
            'shotSeq': 1,
            ...extra,
          };
      // Guest calibrated but aiming 150 deg away -> MISS, no damage.
      host.input(1, hit({'heading': 150, 'calibrated': true, 'blaster': 0}));
      expect(host.duelMatch!.player(0)!.hp, 100);
      expect(host.duelMatch!.missSeq, 1);
      // Facing opponent -> pistol -10.
      now += 500;
      host.input(1, hit({'heading': 5, 'calibrated': true, 'blaster': 0}));
      expect(host.duelMatch!.player(0)!.hp, 90);
      // Uncalibrated (v5 fallback) -> still hits, sniper -34.
      now += 500;
      host.input(1, hit({'heading': 170, 'calibrated': false, 'blaster': 3}));
      expect(host.duelMatch!.player(0)!.hp, 56);
      // HEADING broadcast stored; shot without heading uses it (stale ok
      // within 3 s): broadcast facing-away, then fire bare -> miss.
      now += 500;
      host.input(1, {
        'v': 1,
        'roomId': host.room,
        'type': 'HEADING',
        'matchId': 1,
        'seq': 0,
        'heading': 140,
        'calibrated': true,
      });
      now += 500;
      host.input(1, hit({'blaster': 0}));
      expect(host.duelMatch!.player(0)!.hp, 56);
      expect(host.duelMatch!.missSeq, 2);
      // Broadcast snapshot validates on clients.
      final snap = sent.lastWhere((m) => m['type'] == 'DUEL_STATE');
      expect(validHost(snap), isTrue);
    });

    test('4 players start as 2v2 with friendly fire off', () async {
      var now = 200000;
      final host = await Host.open(
          InternetAddress.loopbackIPv4, 'Host', 0, (_) {}, (_) async => true,
          port: 0, now: () => now, automatic: false, duel: true);
      addTearDown(host.close);
      for (var i = 1; i < 4; i++) {
        host.players[i] = Player(i, 'P$i', 0);
      }
      host.locked = true;
      host.match = 1;
      host.begin();
      expect(host.duelMatch!.teamMode, isTrue);
      expect(host.duelMatch!.player(0)!.team, 0);
      expect(host.duelMatch!.player(1)!.team, 1);
      // Host (ALPHA) shooting teammate 2: rejected.
      host.input(0, {
        'v': 1,
        'roomId': host.room,
        'type': 'DUEL_HIT',
        'matchId': 1,
        'seq': 0,
        'targetId': 2,
        'headshot': false,
        'shotSeq': 1,
        'calibrated': false,
        'blaster': 0,
      });
      expect(host.duelMatch!.player(2)!.hp, 100);
      // Round timer expiry via pump: BRAVO damaged, ALPHA wins on HP.
      now += 500;
      host.input(0, {
        'v': 1,
        'roomId': host.room,
        'type': 'DUEL_HIT',
        'matchId': 1,
        'seq': 0,
        'targetId': 1,
        'headshot': false,
        'shotSeq': 2,
        'calibrated': false,
        'blaster': 0,
      });
      expect(host.duelMatch!.player(1)!.hp, 90);
      now += 121000;
      host.pump();
      expect(host.duelMatch!.phase, DuelPhase.roundOver);
      expect(host.duelMatch!.roundWinnerTeam, 0);
    });
  });
}
