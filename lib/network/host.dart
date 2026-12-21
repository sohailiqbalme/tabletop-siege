import 'dart:async';
import 'dart:io';
import 'dart:math';
import '../game/blaster.dart';
import '../game/duel.dart';
import '../game/heading_targeting.dart';
import '../game/referee.dart';
import '../game/simulation.dart';
import 'protocol.dart';

class Player {
  Player(this.id, this.name, this.mode);
  final int id;
  final String name;
  int mode;
  final token = opaque();
  bool ready = false, calibrated = false;
  Wire? wire;
  int? away;
  bool get online => away == null;
  Message get data => {
        'id': id,
        'name': name,
        'mode': mode,
        'ready': ready,
        'calibrated': calibrated,
        'online': online,
        // Lobby team by slot parity: even ALPHA, odd BRAVO (2v2 at 4).
        'team': id % 2
      };
}

class Host {
  Host._(this.server, String name, int mode, this.local, this.approve,
      this.time,
      {this.duelMode = false}) {
    players[0] = Player(0, name, mode);
    clock = FixedClock(() => time() * 1000)..reset();
    server.listen(_connect, onError: (Object _) => close());
  }
  static Future<Host> open(InternetAddress address, String name, int mode,
      void Function(Message) local, Future<bool> Function(String) approve,
      {int port = tcpPort,
      int Function()? now,
      bool automatic = true,
      bool duel = false}) async {
    final watch = Stopwatch()..start();
    final h = Host._(await ServerSocket.bind(address, port), name, mode, local,
        approve, now ?? () => watch.elapsedMilliseconds,
        duelMode: duel);
    if (automatic) {
      h.timer =
          Timer.periodic(const Duration(milliseconds: 15), (_) => h.pump());
    }
    h.lobby();
    return h;
  }

  final ServerSocket server;
  final void Function(Message) local;
  final Future<bool> Function(String) approve;
  final int Function() time;
  final String room = opaque(), code = roomCode();
  final players = <int, Player>{};
  final links = <Wire, int>{};
  final attempts = <String, (int, int)>{};
  late final FixedClock clock;
  Timer? timer;
  Referee? ref;
  final bool duelMode;
  DuelMatch? duelMatch;
  int _duelNextAt = 0, _duelCountdownSent = -1;
  int _duelRoundStartMs = 0, _duelTimeSent = -1;
  int _duelBeatAt = 0, _pausedAt = 0;
  final Map<int, int> _lastDuelHitAt = {};

  /// Latest broadcast heading per player: id -> (headingDeg, calibrated, atMs).
  final Map<int, (double, bool, int)> _headings = {};
  final Map<int, int> _lastHeadingAt = {};
  Simulation? get world => ref?.world;
  int match = 0, _serial = 0, _nextBeat = 0, _start = 0, seed = 0;
  bool closed = false, paused = false, locked = false, running = false;
  int get countdown =>
      _start == 0 ? 0 : max(0, ((_start - time()) / 1000).ceil());
  int get active => players.values.where((p) => p.online).length;
  List<Message> get roster => players.values.map((p) => p.data).toList();
  int get duelCountdown => _duelNextAt == 0
      ? 0
      : max(0, ((_duelNextAt - time()) / 1000).ceil());
  Message duelSnapshot() {
    final d = duelMatch!;
    if (d.phase == DuelPhase.fighting && _duelRoundStartMs > 0) {
      d.timeLeftSec = roundTimeLeftSec(_duelRoundStartMs, time());
    }
    return packet('DUEL_STATE', d.toMessageFields(duelCountdown));
  }
  Message packet(String type, [Message? fields]) => {
        'v': version,
        'roomId': room,
        'type': type,
        'matchId': match,
        'seq': 0,
        ...?fields
      };
  void send(int actor, Message m) {
    if (actor == 0) {
      local(m);
    } else {
      players[actor]?.wire?.send(m);
    }
  }

  void all(Message m) {
    for (final p in players.values.toList()) {
      send(p.id, m);
    }
  }

  void lobby() => all(packet('LOBBY', {
        'players': roster,
        'countdown': countdown,
        'paused': paused,
        'locked': locked,
        'duel': duelMode
      }));
  void _connect(Socket s) {
    if (closed || links.length >= 10) {
      s.destroy();
      return;
    }
    final ip = s.remoteAddress.address;
    late final Wire wire;
    Player? user;
    var joining = false;
    void reject(String reason) =>
        wire.send(packet('ERROR', {'code': reason, 'recoverable': true}));
    void leave() {
      links.remove(wire);
      final p = user;
      if (p != null && p.wire == wire && !closed) {
        p.wire = null;
        p.away = time();
        lobby();
      }
    }

    void attach(Player p) {
      links[wire] = time();
      user = p;
      p.away = null;
      p.wire = wire;
      players[p.id] = p;
      wire.send(packet('WELCOME', {
        'assignedId': p.id,
        'reconnectToken': p.token,
        'roster': roster,
        'rules': 1,
        'lastShot': ref?.accepted[p.id] ?? 0,
        'seen': ref?.seen[p.id] ?? 0,
        'duel': duelMode
      }));
      lobby();
      if (running || world?.ended == true || duelMatch != null) {
        wire.send(startMessage);
        if (duelMatch != null) {
          wire.send(duelSnapshot());
        } else {
          wire.send(snapshot());
          if (world!.ended) wire.send(endMessage);
        }
      }
    }

    Future<void> join(Message m) async {
      final token = m['reconnectToken'];
      if (token != null) {
        for (final p in players.values) {
          if (p.id != 0 &&
              p.token == token &&
              p.away != null &&
              time() - p.away! < 15000) {
            attach(p);
            return;
          }
        }
        reject('Slot expired');
        return;
      }
      final attempt = attempts[ip];
      if (attempt != null && time() - attempt.$1 < 30000 && attempt.$2 >= 5) {
        reject('Wait 30 seconds');
        return;
      }
      if (m['code'] != code) {
        if (attempts.length >= 64) attempts.remove(attempts.keys.first);
        attempts[ip] = attempt == null || time() - attempt.$1 >= 30000
            ? (time(), 1)
            : (attempt.$1, attempt.$2 + 1);
        reject('Wrong code');
        return;
      }
      if (locked || players.length >= 4) {
        reject('Room full or locked');
        return;
      }
      final name = m['displayName'] as String;
      var accepted = false;
      try {
        accepted = await approve(name).timeout(const Duration(seconds: 20));
      } on Object {
        accepted = false;
      }
      if (wire.closed || closed) return;
      if (!accepted || locked || players.length >= 4) {
        reject('Join declined');
        return;
      }
      final id = [1, 2, 3].firstWhere((i) => !players.containsKey(i));
      attach(Player(id, name, m['controlMode'] as int));
    }

    wire = Wire(s, (m) {
      if (m['v'] != version) {
        reject('Update required');
        return;
      }
      if (m['roomId'] != room || !validGuest(m)) {
        reject('Invalid request');
        return;
      }
      if (user == null) {
        if (joining || m['type'] != 'JOIN') {
          reject('Expected one JOIN');
          return;
        }
        joining = true;
        links[wire] = time() + 18000;
        join(m);
        return;
      }
      links[wire] = time();
      if (m['type'] == 'JOIN') {
        reject('Already joined');
        return;
      }
      if (m['type'] == 'LEAVE') {
        final p = user!;
        wire.close();
        if (locked) {
          p.away = time() - 15000;
          // Explicit leave mid-duel: forfeit now so the round can end
          // instead of everyone shooting a ghost until the timer.
          if (duelMode) _forfeit(p.id);
        } else {
          players.remove(p.id);
        }
        lobby();
        return;
      }
      input(user!.id, m);
    }, leave);
    links[wire] = time();
    wire.send(packet('HELLO'));
  }

  /// Eliminates a departed duel player and broadcasts the result,
  /// scheduling the next round / ending the match exactly like a kill.
  void _forfeit(int playerId) {
    final d = duelMatch;
    if (d == null || !d.forfeit(playerId)) return;
    if (d.phase == DuelPhase.roundOver) {
      _duelNextAt = time() + 4000;
      _duelCountdownSent = duelCountdown;
    }
    if (d.phase == DuelPhase.matchOver) running = false;
    all(duelSnapshot());
  }

  void input(int id, Message m) {
    final p = players[id];
    if (p == null || !p.online || !validGuest(m) || closed) return;
    if (m['type'] == 'PING') {
      send(
          id,
          packet('PONG',
              {'localTime': m['localTime'], 'hostTick': world?.tick ?? 0}));
      return;
    }
    if (m['matchId'] != match) return;
    if (m['type'] == 'READY' && !locked) {
      p.calibrated = m['calibrated'] as bool;
      p.ready = p.calibrated && m['ready'] == true;
      p.mode = m['controlMode'] as int;
      lobby();
      return;
    }
    if (duelMode) {
      if (!running || paused || _start != 0 || duelMatch == null) return;
      final nowMs = time();
      if (m['type'] == 'HEADING') {
        // Broadcast heading, rate-limited to ~5/s per player.
        if (nowMs - (_lastHeadingAt[id] ?? -1000) < 180) return;
        _lastHeadingAt[id] = nowMs;
        _headings[id] = (
          (m['heading'] as num).toDouble(),
          m['calibrated'] as bool,
          nowMs
        );
        return;
      }
      if (m['type'] != 'DUEL_HIT') return;
      if (nowMs - (_lastDuelHitAt[id] ?? -1000) < 90) return;
      _lastDuelHitAt[id] = nowMs;
      final targetId = m['targetId'] as int;
      // Reject impossible shots up front: without this a dead/self/
      // friendly-fire claim aimed away would still record a MISS event
      // and spam every phone's kill feed.
      final shooterP = duelMatch!.player(id);
      final targetP = duelMatch!.player(targetId);
      if (shooterP == null ||
          targetP == null ||
          targetId == id ||
          !shooterP.alive ||
          !targetP.alive ||
          (duelMatch!.teamMode &&
              shooterP.team >= 0 &&
              shooterP.team == targetP.team)) {
        return;
      }
      final headshot = m['headshot'] as bool;
      final blaster = BlasterType
          .values[(m['blaster'] as int? ?? 0).clamp(0, 3)];
      // Host-authoritative heading cone: prefer the heading on the shot,
      // else the last broadcast; stale/missing/uncalibrated falls back to
      // the v5 centred-aim hit so the demo never does nothing.
      final stored = _headings[id];
      final shotHeading = (m['heading'] as num?)?.toDouble();
      final heading = shotHeading ?? stored?.$1;
      final calibrated =
          (m['calibrated'] as bool?) ?? stored?.$2 ?? false;
      final ageMs = shotHeading != null
          ? 0
          : (stored == null ? null : nowMs - stored.$3);
      final ids = duelMatch!.players.keys.toList()..sort();
      final bearing = relativeBearingDeg(
          ids.indexOf(id), ids.indexOf(targetId), ids.length);
      // A centred marker-tag lock is stronger evidence than heading, so
      // it bypasses the cone; holding AIM steadies (+8 deg cone).
      final verdict = m['markerLock'] == true
          ? const HeadingShotResult(HeadingShotOutcome.coneHit)
          : evaluateHeadingShot(
              aimHeadingDeg: heading,
              targetDirectionDeg: bearing,
              coneDeg: defaultConeDeg +
                  blaster.hitBonusDegrees +
                  (m['aimHeld'] == true ? 8 : 0),
              calibrated: calibrated,
              sampleAgeMs: ageMs,
            );
      if (!verdict.isHit) {
        duelMatch!.recordMiss(id, targetId);
        all(duelSnapshot());
        return;
      }
      final distCm = m['distCm'] as int?;
      final result = duelMatch!.applyHit(id, targetId,
          headshot: headshot,
          damageOverride: blaster.duelDamageAt(
              headshot: headshot,
              distanceMeters: distCm == null ? null : distCm / 100),
          shotHeadingDeg: heading?.round());
      if (!result.accepted) return;
      if (duelMatch!.phase == DuelPhase.roundOver) {
        _duelNextAt = nowMs + 4000;
        _duelCountdownSent = duelCountdown;
      }
      if (duelMatch!.phase == DuelPhase.matchOver) {
        running = false;
      }
      all(duelSnapshot());
      return;
    }
    if (!running || paused || _start != 0 || world!.ended) return;
    final r = ref!;
    final ok = r.enqueue(() {
      switch (m['type']) {
        case 'FIRE':
          r.shot((
            actor: id,
            seq: m['shotSeq'] as int,
            tick: m['displayedTick'] as int,
            yaw: (m['yaw'] as num).toDouble(),
            pitch: (m['pitch'] as num).toDouble()
          ));
        case 'MARK':
          world!.mark(id, m['targetId'] as int);
        case 'SHIELD':
          world!.shield(actor: id);
      }
    });
    if (!ok) p.wire?.close();
  }

  bool get canStart =>
      !locked &&
      players.length >= 2 &&
      players.values.every((p) => p.online && p.ready && p.calibrated);
  bool start() {
    if (!canStart) return false;
    locked = true;
    match = ++_serial;
    seed = Random.secure().nextInt(1 << 30);
    _start = time() + 3000;
    lobby();
    return true;
  }

  Message get startMessage => packet('START',
      {'seed': seed, 'startTick': 0, 'balanceVersion': 1, 'duel': duelMode});
  Message get endMessage => packet(
      'END', {...state(), 'reason': world!.hp > 0 ? 'Victory' : 'Defeat'});
  void begin() {
    if (duelMode) {
      // 4 players = 2v2 (ALPHA even slots, BRAVO odd, friendly fire off);
      // 2-3 players stay free-for-all.
      final teamGame = players.length == 4;
      duelMatch = DuelMatch(
          {for (final p in players.values) p.id: p.name},
          teams: teamGame
              ? {for (final p in players.values) p.id: p.id % 2}
              : null);
      _duelNextAt = 0;
      _duelRoundStartMs = time();
      _duelTimeSent = DuelMatch.roundLimitSec;
      _headings.clear();
      _lastDuelHitAt.clear();
      _lastHeadingAt.clear();
      _duelBeatAt = time();
      running = true;
      all(startMessage);
      all(duelSnapshot());
      return;
    }
    final w = Simulation(seed: seed, squad: true, activePlayers: active);
    ref = Referee(
        w,
        (r) => send(
            r.shot.actor,
            packet('SHOT_RESULT', {
              'shotSeq': r.shot.seq,
              'accepted': r.accepted,
              'hitId': r.hit,
              'damage': r.damage,
              'eventId': r.event
            })),
        (id, effect, actor, e) => all(packet('EVENT', {
              'eventId': id,
              'tick': w.tick,
              'effect': effect,
              'targetId': e?.id ?? 0,
              'actorId': actor,
              'yaw': e?.angle ?? 0,
              'pitch': e?.pitch ?? 0
            })));
    running = true;
    all(startMessage);
    all(snapshot());
  }

  Message state() {
    final w = world!;
    return {
      'tick': w.tick,
      'wave': w.wave,
      'hp': w.hp,
      'score': w.score,
      'next': w.nextWave,
      'left': w.left,
      'shield': w.shieldUntil,
      'kills': w.kills,
      'enemies': [
        for (final e in w.enemies)
          if (e.active)
            [
              e.id,
              e.type.index,
              (e.angle * 1000).round(),
              (e.pitch * 1000).round(),
              (e.progress * 10000).round(),
              e.hp,
              e.maxHp,
              e.segments,
              e.first,
              e.restore,
              e.pulse,
              e.flight
            ]
      ],
      'players': [
        for (final p in players.values) w.stats[p.id].row(p.id, p.online)
      ],
      'marks': List.of(w.marks)
    };
  }

  Message snapshot() => packet('STATE', state());
  void pump() {
    if (closed) return;
    final now = time();
    if (now >= _nextBeat) {
      _nextBeat = now + 1000;
      for (final wire in links.keys.toList()) {
        if (now - links[wire]! >= 4000) wire.close();
      }
      if (!locked) {
        final before = players.length;
        players.removeWhere((i, p) => p.away != null && now - p.away! >= 15000);
        if (players.length != before) lobby();
      }
      if (_start != 0 || paused) lobby();
    }
    if (paused) return;
    if (duelMode && duelMatch != null && _start == 0) {
      final d = duelMatch!;
      // Reconnect window expired mid-duel: forfeit the departed player
      // so the round is not held hostage by a ghost.
      for (final p in players.values.toList()) {
        if (p.id != 0 &&
            p.away != null &&
            now - p.away! >= 15000 &&
            d.player(p.id)?.left == false) {
          _forfeit(p.id);
        }
      }
      // Heartbeat in EVERY phase. Without it the match-over podium sent
      // nothing, guests saw 4 s of silence, dropped and reconnect-looped
      // (flickering "Reconnecting…" over the results).
      if (now - _duelBeatAt >= 1000) {
        _duelBeatAt = now;
        all(duelSnapshot());
      }
      if (d.phase == DuelPhase.fighting && _duelRoundStartMs > 0) {
        final left = roundTimeLeftSec(_duelRoundStartMs, now);
        if (left <= 0) {
          if (d.timeoutRound()) {
            if (d.phase == DuelPhase.roundOver) {
              _duelNextAt = now + 4000;
              _duelCountdownSent = duelCountdown;
            }
            if (d.phase == DuelPhase.matchOver) running = false;
            all(duelSnapshot());
          }
        } else if (left != _duelTimeSent) {
          _duelTimeSent = left;
          all(duelSnapshot());
        }
      }
      if (d.phase == DuelPhase.roundOver && _duelNextAt != 0) {
        if (now >= _duelNextAt) {
          _duelNextAt = 0;
          d.nextRound();
          _duelRoundStartMs = now;
          _duelTimeSent = DuelMatch.roundLimitSec;
          running = d.phase != DuelPhase.matchOver;
          // nextRound can decide immediately (everyone else left):
          // schedule the following break instead of stalling.
          if (d.phase == DuelPhase.roundOver) {
            _duelNextAt = now + 4000;
            _duelCountdownSent = duelCountdown;
          }
          all(duelSnapshot());
        } else if (duelCountdown != _duelCountdownSent) {
          _duelCountdownSent = duelCountdown;
          all(duelSnapshot());
        }
      }
    }
    if (_start != 0 && now >= _start) {
      _start = 0;
      clock.reset();
      lobby();
      if (!running && duelMatch?.phase != DuelPhase.matchOver) begin();
    }
    if (!running || _start != 0 || duelMode) return;
    clock.pump(() {
      if (!running) return;
      world!.activePlayers = active;
      ref!.advance();
      if (world!.ended) {
        running = false;
        all(endMessage);
      } else if (world!.tick % 3 == 0) {
        all(snapshot());
      }
    });
  }

  void pause(bool value) {
    if (!locked || paused == value || world?.ended == true) return;
    // Podium is final: backgrounding the host there must not arm the
    // resume countdown, which used to auto-restart a fresh match.
    if (duelMode && duelMatch?.phase == DuelPhase.matchOver) return;
    if (value && running && !duelMode) {
      ref!.cancelPending();
      world!.effect?.call('pause', 0, null);
    }
    if (value) {
      _pausedAt = time();
    } else if (_pausedAt != 0) {
      // Shift duel deadlines by the paused span + the 3 s resume
      // countdown, so the round clock / next-round break do not burn
      // (or instantly time out) while the host app was backgrounded.
      final shift = time() - _pausedAt + 3000;
      if (_duelRoundStartMs > 0) _duelRoundStartMs += shift;
      if (_duelNextAt != 0) _duelNextAt += shift;
      _pausedAt = 0;
    }
    paused = value;
    _start = value ? 0 : time() + 3000;
    lobby();
  }

  void rematch() {
    if (duelMode) {
      if (duelMatch?.phase != DuelPhase.matchOver) return;
      duelMatch = null;
      _duelNextAt = 0;
      _headings.clear();
      _lastDuelHitAt.clear();
      _lastHeadingAt.clear();
      locked = false;
      running = false;
      match = 0;
      // Keep players inside their 15 s reconnect window: a guest in a
      // brief Wi-Fi gap at podium time must not lose their slot.
      players.removeWhere(
          (i, p) => p.away != null && time() - p.away! >= 15000);
      for (final p in players.values) {
        p.ready = false;
        p.calibrated = false;
      }
      lobby();
      return;
    }
    if (world?.ended != true) return;
    locked = false;
    match = 0;
    ref = null;
    players.removeWhere(
        (i, p) => p.away != null && time() - p.away! >= 15000);
    for (final p in players.values) {
      p.ready = false;
      p.calibrated = false;
    }
    lobby();
  }

  Future<void> close() async {
    if (closed) return;
    closed = true;
    timer?.cancel();
    for (final wire in links.keys.toList()) {
      wire.close();
    }
    players.clear();
    await server.close();
  }
}
