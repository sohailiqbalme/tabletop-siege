import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/referee.dart';
import 'package:tabletop_siege/game/simulation.dart';
import 'package:tabletop_siege/network/client.dart';
import 'package:tabletop_siege/network/discovery.dart';
import 'package:tabletop_siege/network/protocol.dart';

final ip = InternetAddress.loopbackIPv4;
Future<void> until(bool Function() ok) async {
  final source = StackTrace.current;
  final watch = Stopwatch()..start();
  while (!ok()) {
    if (watch.elapsedMilliseconds > 3000) fail('network timeout $source');
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
}

class Room {
  int now = 0;
  late final local = Client('Lead', 0, manual: true, now: () => now);
  final guests = <Client>[];
  Future<void> open() async {
    await local.create(ip, (_) async => true, port: 0);
    addTearDown(close);
  }

  Future<Client> add({String? code}) async {
    final c = Client('Jet', 2, manual: true, now: () => now);
    guests.add(c);
    await c.join(ip, code ?? local.host!.code, port: local.port);
    await until(() => c.joined || c.error.isNotEmpty);
    return c;
  }

  Future<void> start() async {
    final h = local.host!;
    local.ready(true, true);
    for (final c in guests) {
      if (c.joined && !c.closed) c.ready(true, true);
    }
    await until(() => h.canStart);
    expect(h.start(), isTrue);
    now += 3000;
    h.pump();
    await until(() => guests
        .where((c) => c.joined && !c.closed)
        .every((c) => c.started && c.match == local.match));
  }

  Future<void> close() async {
    for (final c in guests) {
      await c.close();
    }
    await local.close();
  }
}

void main() {
  test('fragmented coalesced split UTF-8 and bounded input', () {
    final frame = encode(
        {'v': 1, 'type': 'HELLO', 'roomId': '✈', 'matchId': 0, 'seq': 1});
    final lines = Lines();
    final events = <Message>[];
    for (final b in frame) {
      lines.add([b], events.add);
    }
    lines.add([...frame, ...frame], events.add);
    expect(events.length, 3);
    expect(events.first['roomId'], '✈');
    expect(() => lines.add(List.filled(8193, 65), events.add),
        throwsFormatException);
    expect(() => Lines().add(utf8.encode('[]\n'), events.add),
        throwsFormatException);
    expect(() => Lines().add([255, 10], events.add), throwsFormatException);
    for (final yaw in [double.infinity, double.nan, 181, '7']) {
      expect(
          validGuest({
            'type': 'FIRE',
            'yaw': yaw,
            'pitch': 0,
            'shotSeq': 1,
            'displayedTick': 0
          }),
          isFalse);
    }
  });
  test('six ticks, seven, future, pooled spawn and repeated sequence', () {
    final w = Simulation(seed: 1, squad: true);
    final e = w.enemies.first
      ..reset(type: EnemyType.tank, angle: 0, travelDuration: 200, id: 8);
    final results = <Result>[];
    final r = Referee(w, results.add, (i, s, a, e) {});
    for (var i = 0; i < 7; i++) {
      w.tick++;
      r.remember();
    }
    void fire(int a, int tick) =>
        r.shot((actor: a, seq: 1, tick: tick, yaw: 0, pitch: 0));
    fire(0, 1);
    fire(0, 1);
    fire(1, 0);
    fire(2, 8);
    e.id = 9;
    fire(3, 1);
    expect(results.map((s) => s.accepted), [true, false, false, false, true]);
    expect(results.last.hit, 0);
    expect(e.hp, 2);
  });
  test('UDP unicast listing omits code, manual IP when discovery fails',
      () async {
    final r = Room();
    await r.open();
    final host = Discovery(), guest = Discovery(), blocked = Discovery();
    addTearDown(host.close);
    addTearDown(guest.close);
    addTearDown(blocked.close);
    await host.start(() {}, host: r.local.host, port: 0);
    final port = host.socket!.port;
    await guest.start(() {}, destination: ip, port: port);
    await until(() => guest.rooms.isNotEmpty);
    expect(guest.rooms.values.first.containsKey('code'), isFalse);
    await blocked.start(() {}, host: r.local.host, port: port);
    expect(blocked.issue, contains('unavailable'));
    expect((await r.add()).joined, isTrue);
  });
  test('wrong version and stale token are rejected over TCP', () async {
    final r = Room();
    await r.open();
    for (final v in [2, 1]) {
      final socket = await Socket.connect(ip, r.local.port);
      final messages = <Message>[];
      final wire = Wire(socket, messages.add, () {});
      addTearDown(wire.close);
      await until(() => messages.isNotEmpty);
      wire.send({
        'v': v,
        'roomId': r.local.room,
        'type': 'JOIN',
        'code': r.local.host!.code,
        'controlMode': 1,
        'displayName': 'Jet',
        'matchId': 0,
        'reconnectToken': opaque()
      });
      await until(() => messages.length == 2);
      expect(
          messages.last['code'], v == 2 ? 'Update required' : 'Slot expired');
    }
  });
  test('real wrong code, room mismatch, full, duplicate join and unreachable',
      () async {
    final room = Room();
    await room.open();
    final h = room.local.host!;
    final bad = await room.add(code: h.code == '111111' ? '222222' : '111111');
    expect(bad.error, 'Wrong code');
    final c = await room.add();
    c.send('JOIN', {'code': h.code, 'displayName': 'Jet', 'controlMode': 2});
    await until(() => c.error.isNotEmpty);
    expect(c.error, 'Already joined');
    final wrong = await room.add();
    wrong.room = 'wrong';
    wrong.ready(true, true);
    await until(() => !h.players[wrong.id]!.online);
    await room.add();
    expect((await room.add()).error, contains('full'));
    final port = h.server.port;
    await room.close();
    final failClient = Client('F', 0, manual: true);
    await failClient.join(ip, '000000', port: port);
    expect(failClient.error, contains('unreachable'));
    await failClient.close();
  });
  test('20 last-HP races per arrival order, one destruction on both peers',
      () async {
    final room = Room();
    await room.open();
    final c = await room.add();
    final local = room.local;
    final h = local.host!;
    for (var round = 0; round < 40; round++) {
      await room.start();
      final w = h.world!;
      w.queue.clear();
      w.wave = 3;
      for (final e in w.enemies) {
        e.deactivate();
      }
      w.enemies.first
        ..reset(type: EnemyType.tank, angle: 0, travelDuration: 9999, id: 33)
        ..hp = 1;
      h.ref!.remember();
      final events = <int>[];
      final remote = <int>[];
      local.observe = (m) {
        if (m['effect'] == 'kill') events.add(m['actorId'] as int);
      };
      c.observe = (m) {
        if (m['effect'] == 'kill') remote.add(m['actorId'] as int);
      };
      h.all(h.snapshot());
      await until(() => c.view.find(33) != null);
      if (round.isEven) {
        local.fire(0, 0);
        c.fire(0, 0);
      } else {
        c.fire(0, 0);
        await until(() => h.ref!.pending == 1);
        local.fire(0, 0);
      }
      await until(() => h.ref!.pending == 2);
      room.now += 34;
      h.pump();
      await until(() => c.result != null);
      expect(events, [round % 2]);
      expect(remote, events);
      expect(w.score, 30);
      expect(w.kills, 1);
      expect(c.view.score, w.score);
      expect(c.result!['players'], local.result!['players']);
      h.rematch();
      await until(() => c.match == 0);
    }
  }, timeout: const Timeout(Duration(seconds: 30)));
  test('four players, jitter, simultaneous shield, paused host and reconnect',
      () async {
    final r = Room();
    await r.open();
    final h = r.local.host!;
    final guests = [await r.add(), await r.add(), await r.add()];
    await r.start();
    final c = guests.first;
    final newcomer = Client('Late', 0, manual: true);
    addTearDown(newcomer.close);
    await newcomer.join(ip, h.code, port: r.local.port);
    await until(() => newcomer.error.isNotEmpty);
    expect(newcomer.error, contains('locked'));
    final effects = <int>[];
    c.observe = (m) {
      if (m['effect'] == 'shield') effects.add(m['actorId'] as int);
    };
    guests[1].shield();
    await until(() => h.ref!.pending == 1);
    r.local.shield();
    final w = h.world!;
    for (final dt in [35, 23, 70, 55, 19, 103]) {
      r.now += dt;
      h.pump();
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await until(() => guests.every((g) => g.current.tick == 9));
    expect(effects, [2]);
    for (final guest in guests) {
      expect(guest.latest!['enemies'], r.local.latest!['enemies']);
      expect(guest.current.hp, w.hp);
    }
    h.pause(true);
    final saved = w.tick;
    r.now += 100;
    h.pump();
    expect(w.tick, saved);
    await until(() => c.suspended);
    h.pause(false);
    await until(() => c.countdown == 3);
    for (var i = 0; i < 3; i++) {
      r.now += 1000;
      for (final g in guests) {
        g.pump();
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
      h.pump();
    }
    expect(w.tick, saved);
    expect(h.paused, isFalse);
    await until(() => !c.paused);
    r.now += 100;
    c.interpolate();
    c.fire(0, 0);
    await until(() => h.ref!.pending == 1);
    h.pump();
    await until(() => c.current.tick == 12);
    expect(w.kills, 1);
    expect(c.view.score, w.score);
    c.wire!.close();
    await until(() => !h.players[1]!.online);
    r.now += 14999;
    c.pump();
    await until(() => c.lost == null && h.players[1]!.online);
    expect(c.seq, 1);
    expect(c.match, h.match);
    c.wire!.close();
    await until(() => !h.players[1]!.online);
    r.now += 15001;
    c.pump();
    expect(c.error, 'Host disconnected');
    expect(h.players[1]!.online, isFalse);
  });
  test(
      'stale match rejected after rematch, deduplicated effects and exact expiry',
      () async {
    final r = Room();
    await r.open();
    final h = r.local.host!;
    final c = await r.add();
    await r.start();
    final old = c.match;
    final first = h.packet('EVENT', {
      'effect': 'kill',
      'actorId': 0,
      'targetId': 1,
      'tick': 0,
      'eventId': 1,
      'yaw': 0,
      'pitch': 0
    });
    var heard = 0;
    c.feedback = (_, x, y) => heard++;
    c.receive(first);
    c.receive(first);
    expect(heard, 1);
    h.world!.hp = 0;
    r.now += 34;
    h.pump();
    await until(() => c.result != null);
    h.rematch();
    await until(() => c.match == 0);
    await r.start();
    expect(c.match, isNot(old));
    expect(c.seq, 0);
    expect(c.view.hp, 100);
    expect(c.view.shieldUntil, 0);
    expect(c.view.score, 0);
    final before = heard;
    c.receive(first);
    expect(heard, before);
    h.input(1, {
      'type': 'FIRE',
      'matchId': old,
      'shotSeq': 1,
      'displayedTick': 0,
      'yaw': 0,
      'pitch': 0
    });
    expect(h.ref!.pending, 0);
    c.wire!.close();
    await until(() => !h.players[1]!.online);
    r.now += 15000;
    c.lost = r.now - 4000;
    c.pump();
    await until(() => c.error.isNotEmpty);
    expect(c.error, 'Slot expired');
  });
  test('host loss and timed-out silent reader, listener port reusable',
      () async {
    final r = Room();
    await r.open();
    final h = r.local.host!;
    final c = await r.add();
    final port = r.local.port;
    await r.start();
    final slow = await Socket.connect(ip, port);
    addTearDown(slow.destroy);
    await until(() => h.links.length == 2);
    for (var i = 0; i < 500; i++) {
      h.all(h.snapshot());
    }
    await Future<void>.delayed(const Duration(milliseconds: 30));
    r.now += 3001;
    expect(c.connection, 'Poor');
    c.pump();
    await until(() => c.lastTraffic == r.now);
    r.now += 1099;
    h.pump();
    await until(() => h.links.length == 1);
    await h.close();
    await until(() => c.lost != null);
    r.now += 15000;
    c.pump();
    expect(c.error, 'Host disconnected');
    final second = Client('Lead', 1);
    await second.create(ip, (_) async => true, port: port);
    expect(second.port, port);
    await second.close();
    expect(second.host!.timer!.isActive, isFalse);
  });
  test('bounds on host replies before mutating view', () async {
    final r = Room();
    await r.open();
    await r.add();
    await r.start();
    final h = r.local.host!;
    final m = h.snapshot();
    expect(validHost(m), isTrue);
    for (final entry in <Message>[
      {'hp': 101},
      {'tick': -1},
      {
        'marks': [1, 2, 3, 4, 5]
      },
      {
        'enemies': [
          [1, 0, 0, double.nan, 0, 1, 1, 0, 0, 0, 0, 270]
        ]
      },
      {
        'players': [
          [4, 1, 2, 3, 4, 5, 6]
        ]
      }
    ]) {
      expect(validHost({...m, ...entry}), isFalse);
    }
  });
  test('slow reader receives latest queued snapshot and ordered events',
      () async {
    final listener = await ServerSocket.bind(ip, 0);
    addTearDown(listener.close);
    final future = listener.first;
    final slow = await Socket.connect(ip, listener.port);
    addTearDown(slow.destroy);
    final sender = Wire(await future, (_) {}, () {});
    addTearDown(sender.close);
    final received = <Message>[];
    for (var i = 0; i < 500; i++) {
      sender.send(
          {'v': 1, 'roomId': 'room', 'type': 'STATE', 'matchId': 1, 'tick': i});
      if (i % 100 == 0) {
        sender.send({
          'v': 1,
          'roomId': 'room',
          'type': 'EVENT',
          'matchId': 1,
          'eventId': i
        });
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
    final receiver = Wire(slow, received.add, () {});
    addTearDown(receiver.close);
    await until(() => received.isNotEmpty && received.last['tick'] == 499);
    expect(received.where((m) => m['type'] == 'STATE').length,
        lessThanOrEqualTo(2));
    expect(received.where((m) => m['type'] == 'EVENT').map((m) => m['eventId']),
        [0, 100, 200, 300, 400]);
  });
}
