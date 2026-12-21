import 'meter.dart';
import 'dart:async';
import 'dart:io';
import '../game/duel.dart';
import '../game/enemy.dart';
import '../game/simulation.dart';
import 'host.dart';
import 'protocol.dart';

class Client implements MatchPort {
  Client(this.name, this.mode,
      {int Function()? now, this.manual = false, this.meter}) {
    final watch = Stopwatch()..start();
    time = now ?? () => watch.elapsedMilliseconds;
  }
  final PayloadMeter? meter;
  final String name;
  int mode;
  final bool manual;
  late final int Function() time;
  Host? host;
  InternetAddress? address;
  int port = tcpPort;
  String room = '', _code = '', _token = '', error = '', expectedRoom = '';
  int id = 0,
      match = 0,
      seq = 0,
      lastEvent = 0,
      lastTraffic = 0,
      countdown = 0,
      rtt = 0;
  int estimatedTickAtPong = 0, pongAt = 0;
  int get estimatedHostTick => paused
      ? current.tick
      : estimatedTickAtPong + ((time() - pongAt) * 30 / 1000).round();
  int? lost;
  int _nextTry = 0, _beat = 0;
  bool duelMode = false;
  DuelMatch? duel;
  int duelCountdown = 0;
  bool connecting = false,
      closed = false,
      joined = false,
      started = false,
      locked = false,
      suspended = false;
  Wire? wire;
  Timer? timer;
  List<Message> roster = [];
  Message? result, latest;
  void Function()? changed;
  void Function(Message)? observe;
  @override
  void Function(String, double, double)? feedback;
  @override
  bool get paused => suspended || countdown > 0 || lost != null;
  @override
  String get connection => host != null
      ? 'Host'
      : lost != null
          ? 'Reconnecting'
          : time() - lastTraffic >= 3000
              ? 'Poor'
              : '$rtt ms';
  @override
  Arena view = Arena();
  Arena previous = Arena(), current = Arena();
  int received = 0;
  Future<void> create(InternetAddress ip, Future<bool> Function(String) approve,
      {int port = tcpPort,
      InternetAddress? bindAddress,
      bool duel = false}) async {
    address = ip;
    duelMode = duel;
    final h = await Host.open(bindAddress ?? ip, name, mode, receive, approve,
        port: port, now: time, automatic: !manual, duel: duel);
    if (closed) {
      await h.close();
      return;
    }
    host = h;
    room = h.room;
    this.port = h.server.port;
    joined = true;
    changed?.call();
  }

  Future<void> join(InternetAddress ip, String code,
      {int port = tcpPort, String roomId = ''}) async {
    address = ip;
    _code = code;
    this.port = port;
    expectedRoom = roomId;
    if (!manual) {
      timer ??=
          Timer.periodic(const Duration(milliseconds: 250), (_) => pump());
    }
    await _connect();
  }

  Future<void> _connect() async {
    if (closed || connecting || wire != null) return;
    connecting = true;
    try {
      final s = await Socket.connect(address, port,
          timeout: const Duration(seconds: 3));
      if (closed || error.isNotEmpty) {
        s.destroy();
        return;
      }
      lastTraffic = time();
      wire = Wire(s, receive, () {
        wire = null;
        if (!closed && error.isEmpty) {
          if (joined) {
            lost ??= time();
          } else {
            error = 'Could not join. Try a private hotspot.';
          }
          changed?.call();
        }
      }, measure: meter?.bytes);
    } on SocketException {
      if (!joined) {
        error = 'Host unreachable. Check IP or try a private hotspot.';
      }
    } finally {
      connecting = false;
      changed?.call();
    }
  }

  void pump() {
    if (closed || host != null || error.isNotEmpty) return;
    final now = time();
    if (wire != null && now - lastTraffic >= (joined ? 4000 : 24000)) {
      lost ??= lastTraffic;
      wire?.close();
    }
    if (lost != null) {
      if (now - lost! >= 15000) {
        error = 'Host disconnected';
        wire?.close();
        changed?.call();
        return;
      }
      if (now >= _nextTry && wire == null) {
        _nextTry = now + 1000;
        _connect();
      }
    } else if (joined && now >= _beat) {
      _beat = now + 1000;
      send('PING', {'localTime': now});
      changed?.call();
    }
  }

  void send(String type, Message fields) {
    final m = <String, dynamic>{
      'v': version,
      'roomId': room,
      'type': type,
      'matchId': match,
      'seq': 0,
      ...fields
    };
    if (host != null) {
      host!.input(0, m);
    } else {
      wire?.send(m);
    }
  }

  int _duelSeq = 0;

  /// Claims a duel hit. Heading/calibration/blaster ride along so the host
  /// can apply the heading cone and gun damage authoritatively; omitting
  /// heading keeps the v5 centred-aim fallback.
  void duelHit(int targetId,
      {required bool headshot,
      double? headingDeg,
      bool calibrated = false,
      int blasterIndex = 0,
      double? distanceMeters,
      bool aimHeld = false,
      bool markerLock = false}) {
    if (!started || duelMode == false) return;
    send('DUEL_HIT', {
      'targetId': targetId,
      'headshot': headshot,
      'shotSeq': ++_duelSeq,
      if (headingDeg != null && headingDeg.isFinite)
        'heading': headingDeg.clamp(-180.0, 180.0),
      'calibrated': calibrated,
      'blaster': blasterIndex.clamp(0, 3),
      if (distanceMeters != null && distanceMeters > 0)
        'distCm': (distanceMeters * 100).round().clamp(1, 2000),
      'aimHeld': aimHeld,
      'markerLock': markerLock,
    });
  }

  /// Broadcasts current aim heading (~4/s from the arena screen).
  void sendHeading(double headingDeg, {required bool calibrated}) {
    if (!started || duelMode == false || !headingDeg.isFinite) return;
    send('HEADING', {
      'heading': headingDeg.clamp(-180.0, 180.0),
      'calibrated': calibrated,
    });
  }

  void ready(bool calibrated, bool ready) => send(
      'READY', {'calibrated': calibrated, 'ready': ready, 'controlMode': mode});
  @override
  void fire(double yaw, double pitch) {
    if (!started || paused || result != null) return;
    meter?.shot(match, seq + 1);
    send('FIRE', {
      'shotSeq': ++seq,
      'displayedTick': view.tick,
      'yaw': yaw,
      'pitch': pitch
    });
  }

  @override
  void shield() => send('SHIELD', {'requestId': time() % 2147483647});
  @override
  void mark(int id) => send('MARK', {'targetId': id});
  void receive(Message m) {
    if (closed) return;
    if (m['v'] != version) {
      error = 'Update required';
      wire?.close();
      changed?.call();
      return;
    }
    if (!validHost(m)) {
      error = 'Invalid host data';
      wire?.close();
      changed?.call();
      return;
    }
    if (m['type'] == 'HELLO') {
      final greeting = m['roomId'] as String;
      if (greeting.length != 24 ||
          expectedRoom.isNotEmpty && expectedRoom != greeting ||
          room.isNotEmpty && room != greeting) {
        error = 'Room changed';
        wire?.close();
        changed?.call();
        return;
      }
      room = greeting;
      send('JOIN', {
        'code': _code,
        'controlMode': mode,
        'displayName': name,
        if (_token.isNotEmpty) 'reconnectToken': _token
      });
      return;
    }
    if (room.isNotEmpty && m['roomId'] != room) {
      error = 'Room changed';
      wire?.close();
      changed?.call();
      return;
    }
    lastTraffic = time();
    final mid = m['matchId'] as int;
    switch (m['type']) {
      case 'ERROR':
        if (lost != null &&
            m['code'] == 'Slot expired' &&
            time() - lost! < 3000) {
          wire?.close();
          return;
        }
        error = m['code'] as String;
        wire?.close();
      case 'WELCOME':
        duelMode = m['duel'] == true;
        id = m['assignedId'] as int;
        _token = m['reconnectToken'] as String;
        joined = true;
        lost = null;
        seq = m['seen'] as int;
      case 'LOBBY':
        if (mid != match) {
          started = false;
          match = mid;
          lastEvent = 0;
          seq = 0;
          result = null;
          latest = null;
          view = Arena();
          previous = Arena();
          current = Arena();
        }
        duelMode = m['duel'] == true;
        if (mid == 0) {
          duel = null;
          duelCountdown = 0;
        }
        roster = (m['players'] as List<dynamic>).cast<Message>();
        countdown = m['countdown'] as int;
        locked = m['locked'] as bool;
        suspended = m['paused'] as bool;
      case 'PONG':
        rtt = time() - (m['localTime'] as int);
        estimatedTickAtPong =
            (m['hostTick'] as int) + (rtt * 30 / 2000).round();
        pongAt = time();
      default:
        if (mid != match || mid == 0) return;
        switch (m['type']) {
          case 'START':
            duelMode = m['duel'] == true;
            started = true;
          case 'DUEL_STATE':
            duelMode = true;
            started = true;
            duelCountdown = m['countdown'] as int;
            duel = DuelMatch.fromMessage(m, {
              for (final p in roster) p['id'] as int: p['name'] as String
            });
            observe?.call(m);
            changed?.call();
            return;
          case 'STATE':
          case 'END':
            if (!started ||
                result != null ||
                !number(m['tick']) ||
                (m['tick'] as int) < current.tick) {
              return;
            }
            final swap = previous;
            previous = current;
            current = swap;
            _read(m, current);
            latest = m;
            received = time();
            if (m['type'] == 'END') {
              result = m;
              view.ended = true;
              feedback?.call('end', 0, 0);
            }
            interpolate();
            if (result == null) {
              observe?.call(m);
              return;
            }
          case 'EVENT':
            if (result != null || (m['eventId'] as int) <= lastEvent) return;
            lastEvent = m['eventId'] as int;
            final effect = m['effect'] as String;
            if (effect != 'pause') {
              feedback?.call(effect, (m['yaw'] as num).toDouble(),
                  (m['pitch'] as num).toDouble());
            }
            observe?.call(m);
            return;
          case 'SHOT_RESULT':
            meter?.confirm(mid, m['shotSeq'] as int, m['accepted'] as bool);
            observe?.call(m);
            return;
          default:
            return;
        }
    }
    observe?.call(m);
    changed?.call();
  }

  void _read(Message m, Arena a) {
    a.nextWave = m['next'] as int;
    a.marks.setAll(0, (m['marks'] as List<dynamic>).cast<int>());
    a.tick = m['tick'] as int;
    a.wave = m['wave'] as int;
    a.hp = m['hp'] as int;
    a.left = m['left'] as int;
    a.score = m['score'] as int;
    a.kills = m['kills'] as int;
    a.shieldUntil = m['shield'] as int;
    for (final e in a.enemies) {
      e.deactivate();
    }
    var i = 0;
    for (final row in (m['enemies'] as List<dynamic>).cast<List<dynamic>>()) {
      final e = a.enemies[i++];
      e.reset(
          type: EnemyType.values[row[1] as int],
          angle: (row[2] as int) / 1000,
          travelDuration: 8,
          id: row[0] as int,
          pitch: (row[3] as int) / 1000);
      e.progress = (row[4] as int) / 10000;
      e.hp = row[5] as int;
      e.maxHp = row[6] as int;
      e.shownSegments = row[7] as int;
      e.armored = e.segments > 0;
      e.first = row[8] as int;
      e.restore = row[9] as int;
      e.pulse = row[10] as int;
      e.flight = row[11] as int;
    }
  }

  @override
  void interpolate() {
    final a = current, b = previous;
    final f = result != null || a.tick - b.tick != 3
        ? 1.0
        : ((time() - received) / 100).clamp(0.0, 1.0);
    view.tick = (b.tick + (a.tick - b.tick) * f).round();
    view.nextWave = a.nextWave;
    view.marks.setAll(0, a.marks);
    view.wave = a.wave;
    view.hp = a.hp;
    view.score = a.score;
    view.kills = a.kills;
    view.left = a.left;
    view.shieldUntil = a.shieldUntil;
    for (var i = 0; i < 6; i++) {
      final e = a.enemies[i], slot = view.enemies[i];
      if (!e.active) {
        slot.active = false;
        continue;
      }
      final old = b.find(e.id) ?? e;
      slot.id = e.id;
      slot.active = true;
      slot.type = e.type;
      slot.hp = e.hp;
      slot.maxHp = e.maxHp;
      slot.shownSegments = e.segments;
      slot.armored = e.armored;
      slot.first = e.first;
      slot.restore = e.restore;
      slot.pulse = e.pulse;
      slot.flight = e.flight;
      slot.angle = old.angle + (e.angle - old.angle) * f;
      slot.pitch = e.pitch;
      slot.progress = old.progress + (e.progress - old.progress) * f;
    }
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    timer?.cancel();
    changed = null;
    feedback = null;
    observe = null;
    if (joined && wire != null) {
      send('LEAVE', {'reason': 'Left'});
    } else {
      wire?.close();
    }
    await host?.close();
  }
}
