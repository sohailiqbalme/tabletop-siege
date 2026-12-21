/// Proper 1v1 duel body-target rules.
///
/// The opponent's body is the target: every bullet that lands on the body
/// deals [bodyDamage], a headshot deals [headshotDamage], and each player
/// starts a round with [maxHp] HP shown over their body. Cover still blocks
/// shots (handled by the marker occlusion check in the AR screen), so
/// hiding your body behind cover genuinely protects your HP.
class DuelState {
  DuelState({this.maxHp = 100});

  static const int bodyDamage = 10;
  static const int headshotDamage = 25;

  final int maxHp;

  /// Remaining HP per opponent marker/player id.
  final Map<int, int> _hp = <int, int>{};
  int kills = 0;
  int headshots = 0;
  int hits = 0;

  int hpOf(int playerId) => _hp[playerId] ?? maxHp;

  /// Applies one landed bullet. Returns damage dealt.
  /// When HP reaches 0 the kill is counted and that player respawns at
  /// full HP for the next round (caller may end the match instead).
  int applyShot(int playerId, {required bool headshot, int? damageOverride}) {
    final damage =
        (damageOverride ?? (headshot ? headshotDamage : bodyDamage))
            .clamp(1, maxHp);
    hits++;
    if (headshot) headshots++;
    final remaining = hpOf(playerId) - damage;
    if (remaining <= 0) {
      kills++;
      _hp[playerId] = maxHp; // respawn for next round
    } else {
      _hp[playerId] = remaining;
    }
    return damage;
  }

  bool isKillShot(int playerId, {required bool headshot, int? damageOverride}) =>
      hpOf(playerId) <=
      (damageOverride ?? (headshot ? headshotDamage : bodyDamage));

  void reset() {
    _hp.clear();
    kills = 0;
    headshots = 0;
    hits = 0;
  }
}

/// Headshot zone: the crosshair (screen centre, 0.5) sits noticeably
/// above the opponent marker centre, i.e. aimed at the head/upper body.
bool isHeadshotAim(double targetCenterY) => (0.5 - targetCenterY) > 0.08;

enum DuelPhase { fighting, roundOver, matchOver }

class DuelPlayerState {
  DuelPlayerState(this.id, this.name, {this.team = -1});
  final int id;
  String name;

  /// 0 = ALPHA, 1 = BRAVO, -1 = free-for-all (no team).
  int team;
  int hp = DuelMatch.maxHp;
  bool alive = true;
  int kills = 0;
  int deaths = 0;
  int roundWins = 0;

  /// Left the match (explicit LEAVE or reconnect window expired).
  /// Left players stay in the wire rows (protocol needs 2-4 rows) but
  /// are never revived by [DuelMatch.nextRound].
  bool left = false;
}

class DuelHitResult {
  const DuelHitResult({
    required this.accepted,
    this.damage = 0,
    this.eliminated = false,
    this.roundWinner = -1,
    this.matchWinner = -1,
  });
  final bool accepted;
  final int damage;
  final bool eliminated;
  final int roundWinner;
  final int matchWinner;
}

/// Host-authoritative free-for-all room duel for 2-4 players.
/// Last player alive wins the round; first to [winsNeeded] round wins
/// wins the match. Pure Dart so host, clients and tests share the rules.
class DuelMatch {
  DuelMatch(Map<int, String> names,
      {this.winsNeeded = 3, Map<int, int>? teams}) {
    for (final e in names.entries) {
      players[e.key] =
          DuelPlayerState(e.key, e.value, team: teams?[e.key] ?? -1);
    }
  }

  /// 2v2 teams: ALPHA (0) vs BRAVO (1). Only when both teams have a player.
  bool get teamMode =>
      players.values.any((p) => p.team == 0) &&
      players.values.any((p) => p.team == 1);
  static String teamLabel(int team) => team == 0 ? 'ALPHA' : 'BRAVO';
  final List<int> teamRoundWins = [0, 0];
  int roundWinnerTeam = -1;
  int matchWinnerTeam = -1;

  /// Round clock (host broadcasts seconds left; 120 s rounds).
  static const int roundLimitSec = 120;
  int timeLeftSec = roundLimitSec;

  /// Last heading-cone miss, so the shooter's phone can show MISS feedback
  /// even though no damage event happened.
  int missSeq = 0;
  int lastMissShooter = -1;
  int lastMissTarget = -1;

  /// Shooter heading (deg, calibration-relative) of the last landed hit,
  /// for the victim's hit-direction indicator. 999 = unknown.
  int lastShotHeadingDeg = 999;

  static const int maxHp = 100;
  static const int bodyDamage = DuelState.bodyDamage;
  static const int headshotDamage = DuelState.headshotDamage;

  final int winsNeeded;
  final Map<int, DuelPlayerState> players = {};
  DuelPhase phase = DuelPhase.fighting;
  int round = 1;
  int roundWinner = -1;
  int matchWinner = -1;
  int eventSeq = 0;
  int lastShooter = -1;
  int lastTarget = -1;
  int lastDamage = 0;
  bool lastHeadshot = false;
  bool lastEliminated = false;

  int get aliveCount => players.values.where((p) => p.alive).length;
  DuelPlayerState? player(int id) => players[id];

  DuelHitResult applyHit(int shooterId, int targetId,
      {required bool headshot, int? damageOverride, int? shotHeadingDeg}) {
    final shooter = players[shooterId];
    final target = players[targetId];
    if (phase != DuelPhase.fighting ||
        shooter == null ||
        target == null ||
        shooterId == targetId ||
        !shooter.alive ||
        !target.alive ||
        (teamMode && shooter.team >= 0 && shooter.team == target.team)) {
      return const DuelHitResult(accepted: false);
    }
    final damage =
        (damageOverride ?? (headshot ? headshotDamage : bodyDamage))
            .clamp(1, maxHp);
    lastShotHeadingDeg = shotHeadingDeg ?? 999;
    target.hp = (target.hp - damage).clamp(0, maxHp);
    eventSeq++;
    lastShooter = shooterId;
    lastTarget = targetId;
    lastDamage = damage;
    lastHeadshot = headshot;
    var eliminated = false;
    if (target.hp <= 0) {
      eliminated = true;
      target.alive = false;
      target.deaths++;
      shooter.kills++;
    }
    lastEliminated = eliminated;
    var rw = -1;
    var mw = -1;
    if (eliminated && _roundDecided()) {
      (rw, mw) = _declareRoundWinner(fallback: shooter);
    }
    return DuelHitResult(
      accepted: true,
      damage: damage,
      eliminated: eliminated,
      roundWinner: rw,
      matchWinner: mw,
    );
  }

  bool _roundDecided() {
    if (!teamMode) return aliveCount <= 1;
    final aliveTeams = {
      for (final p in players.values)
        if (p.alive && p.team >= 0) p.team
    };
    return aliveTeams.length <= 1;
  }

  /// Declares the round winner from who is still alive and advances the
  /// phase to roundOver / matchOver. Returns (roundWinner, matchWinner).
  /// [fallback] wins when nobody is alive (mutual elimination edge).
  /// A winner with no valid team in a team game is treated as FFA so a
  /// mixed/invalid team map can never index teamRoundWins[-1].
  (int, int) _declareRoundWinner({DuelPlayerState? fallback}) {
    final alive = players.values.where((p) => p.alive).toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    final winner = alive.isEmpty ? fallback : alive.first;
    if (winner == null) return (-1, -1);
    roundWinner = winner.id;
    winner.roundWins++;
    var mw = -1;
    if (teamMode && winner.team >= 0 && winner.team <= 1) {
      roundWinnerTeam = winner.team;
      teamRoundWins[winner.team]++;
      if (teamRoundWins[winner.team] >= winsNeeded) {
        mw = winner.id;
        matchWinner = mw;
        matchWinnerTeam = winner.team;
        phase = DuelPhase.matchOver;
      } else {
        phase = DuelPhase.roundOver;
      }
    } else if (winner.roundWins >= winsNeeded) {
      mw = winner.id;
      matchWinner = mw;
      phase = DuelPhase.matchOver;
    } else {
      phase = DuelPhase.roundOver;
    }
    return (winner.id, mw);
  }

  /// A player left the match for good. They are eliminated, never
  /// revived, and the round/match is decided immediately if that leaves
  /// one player/team standing. Returns true when state changed.
  /// Safe in every phase (leaving on the podium only marks them left).
  bool forfeit(int playerId) {
    final p = players[playerId];
    if (p == null || p.left) return false;
    p.left = true;
    final wasAlive = p.alive;
    p.alive = false;
    p.hp = 0;
    if (wasAlive) p.deaths++;
    eventSeq++;
    if (phase == DuelPhase.fighting && _roundDecided()) {
      _declareRoundWinner();
    }
    return true;
  }

  /// Records a heading-cone miss (no damage) for shooter feedback.
  void recordMiss(int shooterId, int targetId) {
    missSeq++;
    lastMissShooter = shooterId;
    lastMissTarget = targetId;
    eventSeq++;
  }

  /// Round clock expired: alive player/team with most total HP wins the
  /// round (ties go to the lowest player id / ALPHA). Returns false when
  /// the round was not fighting.
  bool timeoutRound() {
    if (phase != DuelPhase.fighting) return false;
    final alive = players.values.where((p) => p.alive).toList()
      ..sort((a, b) {
        final byHp = b.hp.compareTo(a.hp);
        return byHp != 0 ? byHp : a.id.compareTo(b.id);
      });
    if (alive.isEmpty) return false;
    var winner = alive.first;
    if (teamMode) {
      final hp = [0, 0];
      for (final p in alive) {
        if (p.team >= 0) hp[p.team] += p.hp;
      }
      final winTeam = hp[1] > hp[0] ? 1 : 0;
      winner = alive.firstWhere((p) => p.team == winTeam,
          orElse: () => alive.first);
      roundWinnerTeam = winTeam;
      teamRoundWins[winTeam]++;
      winner.roundWins++; // keep podium stats consistent with eliminations
      if (teamRoundWins[winTeam] >= winsNeeded) {
        matchWinnerTeam = winTeam;
        matchWinner = winner.id;
        phase = DuelPhase.matchOver;
      } else {
        phase = DuelPhase.roundOver;
      }
    } else {
      winner.roundWins++;
      if (winner.roundWins >= winsNeeded) {
        matchWinner = winner.id;
        phase = DuelPhase.matchOver;
      } else {
        phase = DuelPhase.roundOver;
      }
    }
    roundWinner = winner.id;
    timeLeftSec = 0;
    eventSeq++;
    return true;
  }

  /// Starts the next round: everyone back at full HP.
  bool nextRound() {
    if (phase != DuelPhase.roundOver) return false;
    round++;
    roundWinner = -1;
    roundWinnerTeam = -1;
    timeLeftSec = roundLimitSec;
    lastShooter = -1;
    lastTarget = -1;
    lastDamage = 0;
    lastHeadshot = false;
    lastEliminated = false;
    for (final p in players.values) {
      if (p.left) {
        p.hp = 0;
        p.alive = false;
      } else {
        p.hp = maxHp;
        p.alive = true;
      }
    }
    phase = DuelPhase.fighting;
    // Everyone else left during the break: decide at once instead of
    // starting a round nobody can win by elimination.
    if (_roundDecided()) _declareRoundWinner();
    eventSeq++;
    return true;
  }

  void resetMatch() {
    round = 1;
    roundWinner = -1;
    matchWinner = -1;
    roundWinnerTeam = -1;
    matchWinnerTeam = -1;
    teamRoundWins[0] = 0;
    teamRoundWins[1] = 0;
    timeLeftSec = roundLimitSec;
    phase = DuelPhase.fighting;
    lastShooter = -1;
    lastTarget = -1;
    lastDamage = 0;
    lastHeadshot = false;
    lastEliminated = false;
    lastMissShooter = -1;
    lastMissTarget = -1;
    lastShotHeadingDeg = 999;
    for (final p in players.values) {
      p
        ..hp = maxHp
        ..alive = true
        ..left = false
        ..kills = 0
        ..deaths = 0
        ..roundWins = 0;
    }
    eventSeq++;
  }

  /// Wire rows: [id, hp, alive, kills, roundWins, deaths, team+1]
  /// (team+1 so every value stays a non-negative protocol number).
  List<List<int>> get rows => [
        for (final p in players.values)
          [p.id, p.hp, p.alive ? 1 : 0, p.kills, p.roundWins, p.deaths, p.team + 1]
      ];

  Map<String, dynamic> toMessageFields(int countdown) => {
        'round': round,
        'phase': phase.index,
        'countdown': countdown,
        'players': rows,
        'eventSeq': eventSeq,
        'lastShooter': lastShooter,
        'lastTarget': lastTarget,
        'lastDamage': lastDamage,
        'lastHeadshot': lastHeadshot,
        'lastEliminated': lastEliminated,
        'roundWinner': roundWinner,
        'matchWinner': matchWinner,
        'timeLeftSec': timeLeftSec.clamp(0, roundLimitSec),
        'missSeq': missSeq,
        'lastMissShooter': lastMissShooter,
        'lastMissTarget': lastMissTarget,
        'lastShotHeadingDeg': lastShotHeadingDeg,
        'roundWinnerTeam': roundWinnerTeam,
        'matchWinnerTeam': matchWinnerTeam,
        'teamWins': List<int>.of(teamRoundWins),
      };

  /// Client-side mirror from a DUEL_STATE message. Names come from roster.
  static DuelMatch fromMessage(
      Map<String, dynamic> m, Map<int, String> names) {
    final d = DuelMatch(names);
    d.round = m['round'] as int;
    d.phase = DuelPhase.values[m['phase'] as int];
    d.eventSeq = m['eventSeq'] as int;
    d.lastShooter = m['lastShooter'] as int;
    d.lastTarget = m['lastTarget'] as int;
    d.lastDamage = m['lastDamage'] as int;
    d.lastHeadshot = m['lastHeadshot'] as bool;
    d.lastEliminated = m['lastEliminated'] as bool;
    d.roundWinner = m['roundWinner'] as int;
    d.matchWinner = m['matchWinner'] as int;
    // v6 fields are optional so older snapshots still parse (fallback).
    d.timeLeftSec = (m['timeLeftSec'] as int?) ?? roundLimitSec;
    d.missSeq = (m['missSeq'] as int?) ?? 0;
    d.lastMissShooter = (m['lastMissShooter'] as int?) ?? -1;
    d.lastMissTarget = (m['lastMissTarget'] as int?) ?? -1;
    d.lastShotHeadingDeg = (m['lastShotHeadingDeg'] as int?) ?? 999;
    d.roundWinnerTeam = (m['roundWinnerTeam'] as int?) ?? -1;
    d.matchWinnerTeam = (m['matchWinnerTeam'] as int?) ?? -1;
    final tw = m['teamWins'];
    if (tw is List<dynamic> && tw.length == 2) {
      d.teamRoundWins[0] = tw[0] as int;
      d.teamRoundWins[1] = tw[1] as int;
    }
    for (final row in (m['players'] as List<dynamic>).cast<List<dynamic>>()) {
      final p = d.players[row[0] as int] ??
          (d.players[row[0] as int] =
              DuelPlayerState(row[0] as int, 'Player ${row[0]}'));
      p
        ..hp = row[1] as int
        ..alive = row[2] == 1
        ..kills = row[3] as int
        ..roundWins = row[4] as int
        ..deaths = row[5] as int
        ..team = row.length > 6 ? (row[6] as int) - 1 : -1;
    }
    return d;
  }
}

/// Fallback target when no marker tag is detected (Light Wars-style):
/// the opponent you last hit if still alive, otherwise the alive opponent
/// with lowest HP. Null when no opponent is alive.
int? pickFallbackTarget(DuelMatch duel, int myId, int lastTargetId) {
  final myTeam = duel.player(myId)?.team ?? -1;
  final alive = duel.players.values
      .where((p) =>
          p.id != myId &&
          p.alive &&
          !(duel.teamMode && myTeam >= 0 && p.team == myTeam))
      .toList()
    ..sort((a, b) {
      final aLast = a.id == lastTargetId ? 0 : 1;
      final bLast = b.id == lastTargetId ? 0 : 1;
      if (aLast != bLast) return aLast - bLast;
      return a.hp.compareTo(b.hp);
    });
  return alive.isEmpty ? null : alive.first.id;
}

/// mm:ss clock text for the duel HUD (never negative).
String formatClock(int totalSeconds) {
  final t = totalSeconds < 0 ? 0 : totalSeconds;
  return '${t ~/ 60}:${(t % 60).toString().padLeft(2, '0')}';
}

/// Seconds left in a round that started at [roundStartMs].
int roundTimeLeftSec(int roundStartMs, int nowMs,
    {int limitSec = DuelMatch.roundLimitSec}) {
  final elapsed = (nowMs - roundStartMs) ~/ 1000;
  final left = limitSec - elapsed;
  return left < 0 ? 0 : left;
}
