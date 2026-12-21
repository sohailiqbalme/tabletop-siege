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
