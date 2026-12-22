import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/network/client.dart';
import 'package:tabletop_siege/network/host.dart';
import 'package:tabletop_siege/screens/duel_arena_screen.dart';
import 'package:tabletop_siege/screens/start_screen.dart';
import 'package:tabletop_siege/services/native_vision_service.dart';
import 'package:tabletop_siege/services/settings.dart';

Future<Host> duelHost(List<Map<String, dynamic>> sent, int Function() now,
    {int players = 2}) async {
  final host = await Host.open(
      InternetAddress.loopbackIPv4, 'Host', 0, sent.add, (_) async => true,
      port: 0, now: now, automatic: false, duel: true);
  for (var i = 1; i < players; i++) {
    host.players[i] = Player(i, 'P$i', 0);
  }
  host.locked = true;
  host.match = 1;
  host.begin();
  return host;
}

Map<String, dynamic> hitMsg(Host host, int target, Map<String, dynamic> extra) =>
    {
      'v': 1,
      'roomId': host.room,
      'type': 'DUEL_HIT',
      'matchId': 1,
      'seq': 0,
      'targetId': target,
      'headshot': false,
      'shotSeq': 1,
      ...extra,
    };

void main() {
  group('v7 duel rules: forfeit / left players', () {
    test('2P forfeit wins the round; left player never revives', () {
      final d = DuelMatch({0: 'A', 1: 'B'});
      expect(d.forfeit(1), isTrue);
      expect(d.forfeit(1), isFalse); // idempotent
      expect(d.phase, DuelPhase.roundOver);
      expect(d.roundWinner, 0);
      expect(d.player(1)!.left, isTrue);
      // Next round decides immediately instead of a ghost round.
      expect(d.nextRound(), isTrue);
      expect(d.player(1)!.alive, isFalse);
      expect(d.phase, DuelPhase.roundOver);
      expect(d.player(0)!.roundWins, 2);
      expect(d.nextRound(), isTrue);
      expect(d.phase, DuelPhase.matchOver);
      expect(d.matchWinner, 0);
    });

    test('2v2: one leave continues 1v2, second same-team leave ends round',
        () {
      final d = DuelMatch({0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'},
          teams: {0: 0, 1: 1, 2: 0, 3: 1});
      d.forfeit(1);
      expect(d.phase, DuelPhase.fighting);
      d.forfeit(3);
      expect(d.phase, DuelPhase.roundOver);
      expect(d.roundWinnerTeam, 0);
    });

    test('team timeout also credits the winner roundWins (podium stats)', () {
      final d = DuelMatch({0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'},
          teams: {0: 0, 1: 1, 2: 0, 3: 1});
      d.applyHit(1, 0, headshot: true);
      expect(d.timeoutRound(), isTrue);
      expect(d.teamRoundWins, [0, 1]);
      expect(d.player(d.roundWinner)!.roundWins, 1);
    });

    test('resetMatch clears stale events and left flags', () {
      final d = DuelMatch({0: 'A', 1: 'B'});
      d.applyHit(0, 1, headshot: true);
      d.recordMiss(1, 0);
      d.forfeit(1);
      d.resetMatch();
      expect(d.phase, DuelPhase.fighting);
      expect(d.lastTarget, -1);
      expect(d.lastMissShooter, -1);
      expect(d.player(1)!.left, isFalse);
      expect(d.player(1)!.alive, isTrue);
      expect(d.player(1)!.hp, 100);
    });
  });

  group('v7 host: heartbeat / pause / invalid shots / rematch', () {
    test('match-over podium heartbeats so guests do not reconnect-loop',
        () async {
      var now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now);
      addTearDown(host.close);
      host.duelMatch!.phase = DuelPhase.matchOver;
      host.running = false;
      sent.clear();
      now += 1100;
      host.pump();
      expect(sent.where((m) => m['type'] == 'DUEL_STATE'), isNotEmpty);
      sent.clear();
      host.pump(); // same instant: no flood
      expect(sent.where((m) => m['type'] == 'DUEL_STATE'), isEmpty);
    });

    test('backgrounding host on podium does not restart the match', () async {
      var now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now);
      addTearDown(host.close);
      final match = host.duelMatch!;
      match.phase = DuelPhase.matchOver;
      host.running = false;
      host.pause(true);
      expect(host.paused, isFalse);
      host.pause(false);
      now += 10000;
      host.pump();
      expect(identical(host.duelMatch, match), isTrue);
      expect(host.duelMatch!.phase, DuelPhase.matchOver);
    });

    test('pause shifts the round clock instead of timing out', () async {
      var now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now);
      addTearDown(host.close);
      now += 60000; // 60 s into the round
      host.pause(true);
      now += 300000; // host app backgrounded 5 minutes
      host.pause(false);
      now += 3000; // resume countdown
      host.pump();
      expect(host.duelMatch!.phase, DuelPhase.fighting);
      expect(host.duelSnapshot()['timeLeftSec'], inInclusiveRange(55, 62));
    });

    test('friendly / dead / self shots never record a MISS event', () async {
      var now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now, players: 4);
      addTearDown(host.close);
      // Friendly fire aimed away used to recordMiss before rejection.
      host.input(0, hitMsg(host, 2, {'heading': 170, 'calibrated': true}));
      expect(host.duelMatch!.missSeq, 0);
      // Self target.
      now += 500;
      host.input(0, hitMsg(host, 0, {'heading': 170, 'calibrated': true}));
      expect(host.duelMatch!.missSeq, 0);
      // Dead shooter.
      for (var i = 0; i < 4; i++) {
        host.duelMatch!.applyHit(0, 1, headshot: true);
      }
      expect(host.duelMatch!.player(1)!.alive, isFalse);
      now += 500;
      host.input(1, hitMsg(host, 0, {'heading': 170, 'calibrated': true}));
      expect(host.duelMatch!.missSeq, 0);
      expect(host.duelMatch!.player(0)!.hp, 100);
    });

    test('disconnect past reconnect window forfeits the ghost', () async {
      const now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now);
      addTearDown(host.close);
      host.players[1]!.away = now - 16000;
      host.pump();
      expect(host.duelMatch!.player(1)!.left, isTrue);
      expect(host.duelMatch!.phase, DuelPhase.roundOver);
      expect(host.duelMatch!.roundWinner, 0);
    });

    test('rematch keeps recently-away players, drops expired ones', () async {
      const now = 100000;
      final sent = <Map<String, dynamic>>[];
      final host = await duelHost(sent, () => now, players: 3);
      addTearDown(host.close);
      host.duelMatch!.phase = DuelPhase.matchOver;
      host.players[1]!.away = now - 1000; // brief Wi-Fi gap
      host.players[2]!.away = now - 20000; // gone for good
      host.rematch();
      expect(host.players.containsKey(1), isTrue);
      expect(host.players.containsKey(2), isFalse);
      expect(host.locked, isFalse);
    });
  });

  group('v7 UI polish', () {
    testWidgets('home shows commercial menu and opens multiplayer modes',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: StartScreen()));
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('PLAY'), findsOneWidget);
      expect(find.text('MULTIPLAYER'), findsOneWidget);
      expect(find.text('LOADOUT'), findsOneWidget);
      expect(find.text('PROFILE'), findsOneWidget);
      expect(find.text('SETTINGS'), findsOneWidget);
      expect(find.text('EXIT'), findsOneWidget);
      await tester.tap(find.text('MULTIPLAYER'));
      await tester.pumpAndSettle();
      expect(find.text('ROOM DUEL 2–4'), findsOneWidget);
      expect(find.text('SQUAD DEFENSE'), findsOneWidget);
      expect(find.text('JOIN NEARBY ROOM'), findsOneWidget);
      expect(find.text('MARKER AR ARENA'), findsOneWidget);
    });

    testWidgets('duel HUD: TARGET indicator, ammo refill, left-handed swap',
        (tester) async {
      Settings.current.mirror = false;
      addTearDown(() => Settings.current.mirror = false);
      tester.view.physicalSize = const Size(900, 1500);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final client = Client('Me', 0, manual: true)
        ..duelMode = true
        ..started = true
        ..joined = true
        ..duel = DuelMatch({0: 'Me', 1: 'Sohail'});
      await tester.pumpWidget(MaterialApp(
          home: DuelArenaScreen(
              client: client, visionService: NativeVisionService())));
      await tester.pump();
      // v8 person gate: no person detected = NO TARGET, honestly.
      expect(find.textContaining('NO TARGET'), findsOneWidget);
      final aimX = tester.getCenter(find.text('AIM')).dx;
      final fireX = tester.getCenter(find.text('FIRE')).dx;
      expect(aimX, lessThan(fireX));
      // Fire once, then a new round refills the magazine even at full HP.
      await tester.tap(find.text('FIRE'));
      await tester.pump();
      expect(find.textContaining('11/12'), findsOneWidget);
      client.duel = DuelMatch({0: 'Me', 1: 'Sohail'})..round = 2;
      client.changed?.call();
      await tester.pump();
      expect(find.textContaining('12/12'), findsOneWidget);
      expect(find.textContaining('Round 2'), findsWidgets);
      // Left-handed swap mirrors the rings.
      Settings.current.mirror = true;
      await tester.pumpWidget(MaterialApp(
          home: DuelArenaScreen(
              key: const ValueKey('lefty'),
              client: client,
              visionService: NativeVisionService())));
      await tester.pump();
      expect(tester.getCenter(find.text('FIRE')).dx,
          lessThan(tester.getCenter(find.text('AIM')).dx));
      await tester.pumpWidget(const SizedBox());
    });
  });
}
