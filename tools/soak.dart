import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:tabletop_siege/network/client.dart';
import 'package:tabletop_siege/network/meter.dart';

Future<void> main(List<String> args) async {
  final seconds = args.isEmpty ? 600 : int.parse(args.first);
  final ip = InternetAddress.loopbackIPv4;
  final lead = Client('Lead', 2);
  final squad = [lead];
  final meters = List.generate(3, (_) => PayloadMeter());
  final watch = Stopwatch()..start();
  final states = <int, String>{};
  var compared = 0, round = 0, won = 0;
  final next = List.filled(4, 0);
  try {
    await lead.create(ip, (_) async => true, port: 0);
    final h = lead.host!;
    lead.observe = (m) {
      if (m['type'] == 'STATE' || m['type'] == 'END') {
        final t = m['tick'] as int;
        states[t] =
            jsonEncode([m['enemies'], m['score'], m['players'], m['hp']]);
        if (states.length > 32) states.remove(states.keys.first);
      }
    };
    String? mismatch;
    for (var i = 0; i < 3; i++) {
      final guest = Client('Guest $i', i, meter: meters[i]);
      squad.add(guest);
      guest.observe = (m) {
        if (m['type'] == 'STATE' || m['type'] == 'END') {
          if (states[m['tick']] !=
              jsonEncode([m['enemies'], m['score'], m['players'], m['hp']])) {
            mismatch = 'guest $i at tick ${m['tick']}';
          }
          compared++;
        }
      };
      await guest.join(ip, h.code, port: lead.port);
    }
    var ready = false;
    while (watch.elapsed.inSeconds < seconds) {
      if (mismatch != null) throw StateError(mismatch!);
      for (final c in squad) {
        if (c.error.isNotEmpty) throw StateError(c.error);
        c.interpolate();
        if (!c.started ||
            c.paused ||
            c.result != null ||
            watch.elapsedMilliseconds < next[c.id]) {
          continue;
        }
        final enemies = c.view.enemies.where((e) => e.active);
        if (enemies.isEmpty) continue;
        final e = enemies.first;
        if (c.id == 1) c.mark(e.id);
        c.fire(e.angle, e.pitch);
        next[c.id] = watch.elapsedMilliseconds + 350;
      }
      if (squad.every((c) => c.joined && c.match == 0) && !ready) {
        for (final c in squad) {
          c.ready(true, true);
        }
        ready = true;
      }
      if (h.canStart) {
        h.start();
        round++;
      }
      if (squad.every((c) => c.result != null)) {
        if (lead.view.hp > 0) won++;
        stdout.writeln(
            'round=$round seconds=${watch.elapsed.inSeconds} hp=${lead.view.hp} score=${lead.view.score} sockets=${h.links.length} process_rss=${ProcessInfo.currentRss}');
        h.rematch();
        ready = false;
        states.clear();
      }
      await Future<void>.delayed(const Duration(milliseconds: 12));
    }
    stdout.writeln(
        'sessions=$round won=$won compared=$compared elapsed_ms=${watch.elapsedMilliseconds}');
    for (var i = 0; i < 3; i++) {
      stdout.writeln('guest $i ${meters[i].summary()}');
    }
    if (compared == 0 || mismatch != null || seconds >= 600 && round < 6) {
      throw StateError('Incomplete run');
    }
  } finally {
    for (final c in squad.reversed) {
      await c.close();
    }
  }
}
