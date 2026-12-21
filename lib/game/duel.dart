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
  int applyShot(int playerId, {required bool headshot}) {
    final damage = headshot ? headshotDamage : bodyDamage;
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

  bool isKillShot(int playerId, {required bool headshot}) =>
      hpOf(playerId) <= (headshot ? headshotDamage : bodyDamage);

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
  DuelPlayerState(this.id, this.name);
  final int id;
  String name;
  int hp = DuelMatch.maxHp;
  bool alive = true;
  int kills = 0;
  int deaths = 0;
  int roundWins = 0;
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
  DuelMatch(Map<int, String> names, {this.winsNeeded = 3}) {
    for (final e in names.entries) {
      players[e.key] = DuelPlayerState(e.key, e.value);
    }
  }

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
      {required bool headshot}) {
    final shooter = players[shooterId];
    final target = players[targetId];
    if (phase != DuelPhase.fighting ||
        shooter == null ||
        target == null ||
        shooterId == targetId ||
        !shooter.alive ||
        !target.alive) {
      return const DuelHitResult(accepted: false);
    }
    final damage = headshot ? headshotDamage : bodyDamage;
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
    if (eliminated && aliveCount <= 1) {
      final alive = players.values.where((p) => p.alive).toList();
      final winner = alive.isEmpty ? shooter : alive.first;
      rw = winner.id;
      roundWinner = rw;
      winner.roundWins++;
      if (winner.roundWins >= winsNeeded) {
        mw = winner.id;
        matchWinner = mw;
        phase = DuelPhase.matchOver;
      } else {
        phase = DuelPhase.roundOver;
      }
    }
    return DuelHitResult(
      accepted: true,
      damage: damage,
      eliminated: eliminated,
      roundWinner: rw,
      matchWinner: mw,
    );
  }

  /// Starts the next round: everyone back at full HP.
  bool nextRound() {
    if (phase != DuelPhase.roundOver) return false;
    round++;
    roundWinner = -1;
    lastShooter = -1;
    lastTarget = -1;
    lastDamage = 0;
    lastEliminated = false;
    for (final p in players.values) {
      p.hp = maxHp;
      p.alive = true;
    }
    phase = DuelPhase.fighting;
    eventSeq++;
    return true;
  }

  void resetMatch() {
    round = 1;
    roundWinner = -1;
    matchWinner = -1;
    phase = DuelPhase.fighting;
    for (final p in players.values) {
      p
        ..hp = maxHp
        ..alive = true
        ..kills = 0
        ..deaths = 0
        ..roundWins = 0;
    }
    eventSeq++;
  }

  /// Wire rows: [id, hp, alive, kills, roundWins, deaths]
  List<List<int>> get rows => [
        for (final p in players.values)
          [p.id, p.hp, p.alive ? 1 : 0, p.kills, p.roundWins, p.deaths]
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
    for (final row in (m['players'] as List<dynamic>).cast<List<dynamic>>()) {
      final p = d.players[row[0] as int] ??
          (d.players[row[0] as int] =
              DuelPlayerState(row[0] as int, 'Player ${row[0]}'));
      p
        ..hp = row[1] as int
        ..alive = row[2] == 1
        ..kills = row[3] as int
        ..roundWins = row[4] as int
        ..deaths = row[5] as int;
    }
    return d;
  }
}

/// Fallback target when no marker tag is detected (Light Wars-style):
/// the opponent you last hit if still alive, otherwise the alive opponent
/// with lowest HP. Null when no opponent is alive.
int? pickFallbackTarget(DuelMatch duel, int myId, int lastTargetId) {
  final alive = duel.players.values
      .where((p) => p.id != myId && p.alive)
      .toList()
    ..sort((a, b) {
      final aLast = a.id == lastTargetId ? 0 : 1;
      final bLast = b.id == lastTargetId ? 0 : 1;
      if (aLast != bLast) return aLast - bLast;
      return a.hp.compareTo(b.hp);
    });
  return alive.isEmpty ? null : alive.first.id;
}
