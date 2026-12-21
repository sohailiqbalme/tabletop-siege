import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

typedef Message = Map<String, dynamic>;
const version = 1, tcpPort = 42821, udpPort = 42820;
final _random = Random.secure();
String opaque() =>
    base64Url.encode(List.generate(18, (_) => _random.nextInt(256)));
String roomCode() => _random.nextInt(1000000).toString().padLeft(6, '0');
String callSign() => 'Fox ${_random.nextInt(900) + 100}';
bool number(Object? n, [int max = 2147483647]) =>
    n is int && n >= 0 && n <= max;
bool nameOk(Object? s) =>
    s is String &&
    s.trim().isNotEmpty &&
    s.length <= 16 &&
    !RegExp(r'[\x00-\x1f]').hasMatch(s);
bool angle(Object? n, int bound) => n is num && n.isFinite && n.abs() <= bound;
bool _optAngle(Message m, String k, int bound) =>
    m[k] == null || angle(m[k], bound);
bool _optBool(Message m, String k) => m[k] == null || m[k] is bool;
bool _optNumber(Message m, String k, [int max = 2147483647]) =>
    m[k] == null || number(m[k], max);
bool validGuest(Message m) => switch (m['type']) {
      'JOIN' => m['code'] is String &&
          RegExp(r'^\d{6}$').hasMatch(m['code'] as String) &&
          nameOk(m['displayName']) &&
          number(m['controlMode'], 3) &&
          (m['reconnectToken'] == null ||
              m['reconnectToken'] is String &&
                  (m['reconnectToken'] as String).length == 24),
      'READY' => m['calibrated'] is bool &&
          m['ready'] is bool &&
          number(m['controlMode'], 3),
      'PING' => number(m['localTime'], 1 << 53),
      'LEAVE' => nameOk(m['reason']),
      'FIRE' => number(m['shotSeq']) &&
          number(m['displayedTick']) &&
          angle(m['yaw'], 180) &&
          angle(m['pitch'], 30),
      'MARK' => number(m['targetId']),
      'SHIELD' => number(m['requestId']),
      'DUEL_HIT' => number(m['targetId'], 3) &&
          m['headshot'] is bool &&
          number(m['shotSeq']) &&
          _optAngle(m, 'heading', 180) &&
          _optBool(m, 'calibrated') &&
          _optNumber(m, 'blaster', 3) &&
          _optNumber(m, 'distCm', 2000) &&
          _optBool(m, 'aimHeld') &&
          _optBool(m, 'markerLock'),
      'HEADING' => angle(m['heading'], 180) && m['calibrated'] is bool,
      _ => false
    };
List<int> encode(Message m) => utf8.encode('${jsonEncode(m)}\n');

class Lines {
  final _line = <int>[];
  void add(List<int> data, void Function(Message) receive) {
    for (final b in data) {
      if (b != 10) {
        if (_line.length >= 8192) throw const FormatException('Line too long');
        _line.add(b);
        continue;
      }
      final Object? decoded = jsonDecode(utf8.decode(_line));
      _line.clear();
      if (decoded is! Message ||
          !number(decoded['seq']) ||
          decoded['type'] is! String ||
          decoded['roomId'] is! String ||
          decoded['v'] is! int ||
          !number(decoded['matchId'])) {
        throw const FormatException('Invalid frame');
      }
      receive(decoded);
    }
  }
}

/// Bounded ordered events and one replaceable pending snapshot.
class Wire {
  Wire(this.socket, this.receive, this.disconnected, {this.measure}) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.done.catchError((Object _) {
      close();
    });
    socket.listen((data) {
      measure?.call(false, data.length);
      try {
        lines.add(data, (m) {
          if (closed) return;
          if ((m['seq'] as int) <= last) {
            throw const FormatException('sequence');
          }
          last = m['seq'] as int;
          receive(m);
        });
      } on Object {
        close();
      }
    }, onError: (Object _) => close(), onDone: close, cancelOnError: true);
  }
  final Socket socket;
  final void Function(Message) receive;
  final void Function() disconnected;
  final void Function(bool, int)? measure;
  final lines = Lines();
  final _queue = Queue<Message>();
  int seq = 0, last = -1;
  bool closed = false, _busy = false;
  Message? _state;
  void send(Message m) {
    if (closed) return;
    if (_queue.length >= 64) {
      close();
      return;
    }
    if (m['type'] == 'STATE') {
      _state = m;
    } else {
      if (m['type'] == 'START' ||
          m['type'] == 'END' ||
          m['type'] == 'LOBBY' && m['matchId'] == 0) {
        _state = null;
      }
      _queue.add(m);
    }
    if (!_busy) _drain();
  }

  Future<void> _drain() async {
    _busy = true;
    try {
      while (!closed && (_queue.isNotEmpty || _state != null)) {
        final m = _queue.isEmpty ? _state! : _queue.removeFirst();
        if (identical(m, _state)) _state = null;
        final bytes = encode({...m, 'seq': ++seq});
        socket.add(bytes);
        measure?.call(true, bytes.length);
        await socket.flush().timeout(const Duration(seconds: 3));
        if (m['type'] == 'ERROR' || m['type'] == 'LEAVE') {
          await socket.close();
          close();
        }
      }
    } on Object {
      close();
    } finally {
      _busy = false;
    }
  }

  void close() {
    if (closed) return;
    closed = true;
    _state = null;
    _queue.clear();
    socket.destroy();
    disconnected();
  }
}

bool _opaqueId(Object? value) => value is String && value.length == 24;
bool _roster(Object? value) {
  if (value is! List<dynamic> || value.isEmpty || value.length > 4) {
    return false;
  }
  var slots = 0;
  for (final p in value) {
    if (p is! Message ||
        !number(p['id'], 3) ||
        !nameOk(p['name']) ||
        !number(p['mode'], 3) ||
        p['ready'] is! bool ||
        p['online'] is! bool ||
        p['calibrated'] is! bool ||
        !(p['team'] == null || number(p['team'], 1))) {
      return false;
    }
    final bit = 1 << (p['id'] as int);
    if (slots & bit != 0) return false;
    slots |= bit;
  }
  return slots & 1 != 0;
}

bool _validState(Message m) {
  if (!number(m['tick']) ||
      !number(m['wave'], 3) ||
      m['wave'] == 0 ||
      !number(m['hp'], 100) ||
      !number(m['score']) ||
      !number(m['kills']) ||
      !number(m['left'], 64) ||
      !number(m['shield']) ||
      !number(m['next'])) {
    return false;
  }
  final Object? enemies = m['enemies'],
      players = m['players'],
      marks = m['marks'];
  if (enemies is! List<dynamic> ||
      enemies.length > 6 ||
      players is! List<dynamic> ||
      players.isEmpty ||
      players.length > 4 ||
      marks is! List<dynamic> ||
      marks.length != 4 ||
      !marks.every(number)) {
    return false;
  }
  for (final row in players) {
    if (row is! List<dynamic> ||
        row.length != 7 ||
        !row.every(number) ||
        !number(row[0], 3) ||
        !number(row[1], 1) ||
        (row[6] as int) > (row[5] as int)) {
      return false;
    }
  }
  for (final e in enemies) {
    if (e is! List<dynamic> ||
        e.length != 12 ||
        !number(e[0]) ||
        e[0] == 0 ||
        !number(e[1], 3) ||
        e[2] is! int ||
        !angle(e[2], 180000) ||
        e[3] is! int ||
        !angle(e[3], 30000) ||
        !number(e[4], 10000) ||
        !number(e[5], 24) ||
        !number(e[6], 24) ||
        e[5] == 0 ||
        (e[5] as int) > (e[6] as int) ||
        !number(e[7], 4) ||
        (!number(e[8], 3) && e[8] != -1) ||
        !number(e[9]) ||
        !number(e[10]) ||
        !number(e[11], 330)) {
      return false;
    }
  }
  return true;
}

bool _duelFlag(Message m) => m['duel'] == null || m['duel'] is bool;

bool _validDuelState(Message m) {
  if (!number(m['round'], 99) ||
      m['round'] == 0 ||
      !number(m['phase'], 2) ||
      !number(m['countdown'], 10) ||
      !number(m['eventSeq']) ||
      !(number(m['lastShooter'], 3) || m['lastShooter'] == -1) ||
      !(number(m['lastTarget'], 3) || m['lastTarget'] == -1) ||
      !number(m['lastDamage'], 100) ||
      m['lastHeadshot'] is! bool ||
      m['lastEliminated'] is! bool ||
      !(number(m['roundWinner'], 3) || m['roundWinner'] == -1) ||
      !(number(m['matchWinner'], 3) || m['matchWinner'] == -1)) {
    return false;
  }
  if (!_optNumber(m, 'timeLeftSec', 120) ||
      !_optNumber(m, 'missSeq') ||
      !(m['lastMissShooter'] == null ||
          number(m['lastMissShooter'], 3) ||
          m['lastMissShooter'] == -1) ||
      !(m['lastMissTarget'] == null ||
          number(m['lastMissTarget'], 3) ||
          m['lastMissTarget'] == -1) ||
      !(m['lastShotHeadingDeg'] == null ||
          angle(m['lastShotHeadingDeg'], 180) ||
          m['lastShotHeadingDeg'] == 999) ||
      !(m['roundWinnerTeam'] == null ||
          number(m['roundWinnerTeam'], 1) ||
          m['roundWinnerTeam'] == -1) ||
      !(m['matchWinnerTeam'] == null ||
          number(m['matchWinnerTeam'], 1) ||
          m['matchWinnerTeam'] == -1)) {
    return false;
  }
  final tw = m['teamWins'];
  if (tw != null &&
      (tw is! List<dynamic> ||
          tw.length != 2 ||
          !tw.every((v) => number(v, 99)))) {
    return false;
  }
  final players = m['players'];
  if (players is! List<dynamic> ||
      players.length < 2 ||
      players.length > 4) {
    return false;
  }
  var slots = 0;
  for (final row in players) {
    if (row is! List<dynamic> ||
        (row.length != 6 && row.length != 7) ||
        !row.every(number) ||
        !number(row[0], 3) ||
        !number(row[1], 100) ||
        !number(row[2], 1) ||
        !number(row[4], 99) ||
        (row.length == 7 && !number(row[6], 2))) {
      return false;
    }
    final bit = 1 << (row[0] as int);
    if (slots & bit != 0) return false;
    slots |= bit;
  }
  return true;
}

bool validHost(Message m) =>
    _opaqueId(m['roomId']) &&
    switch (m['type']) {
      'HELLO' => true,
      'ERROR' => m['code'] is String &&
          (m['code'] as String).length <= 64 &&
          m['recoverable'] is bool,
      'WELCOME' => number(m['assignedId'], 3) &&
          _opaqueId(m['reconnectToken']) &&
          _roster(m['roster']) &&
          m['rules'] == 1 &&
          number(m['lastShot']) &&
          number(m['seen']) &&
          _duelFlag(m),
      'LOBBY' => _roster(m['players']) &&
          number(m['countdown'], 3) &&
          m['paused'] is bool &&
          m['locked'] is bool &&
          _duelFlag(m),
      'START' => number(m['seed']) &&
          number(m['startTick']) &&
          m['balanceVersion'] == 1 &&
          _duelFlag(m),
      'DUEL_STATE' => _validDuelState(m),
      'PONG' => number(m['localTime'], 1 << 53) && number(m['hostTick']),
      'STATE' => _validState(m),
      'END' =>
        _validState(m) && (m['reason'] == 'Victory' || m['reason'] == 'Defeat'),
      'EVENT' => number(m['eventId']) &&
          number(m['tick']) &&
          number(m['targetId']) &&
          number(m['actorId'], 3) &&
          angle(m['yaw'], 180) &&
          angle(m['pitch'], 30) &&
          const {'hit', 'armor', 'break', 'kill', 'impact', 'shield', 'pause'}
              .contains(m['effect']),
      'SHOT_RESULT' => number(m['shotSeq']) &&
          m['accepted'] is bool &&
          number(m['hitId']) &&
          number(m['damage'], 1) &&
          number(m['eventId']),
      _ => false
    };
