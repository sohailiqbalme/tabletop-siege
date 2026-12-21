/// Selectable guns (v6): Pistol / SMG / Shotgun / Sniper.
///
/// Two damage scales share one loadout:
///  * [duelDamage]/[headshotDamage] — HP damage vs players (100 HP).
///    No body shot one-shots; only a sniper headshot does.
///  * [damage] — wave-mode bot damage in bot-HP units (drone 1, tank 3,
///    carrier 8), kept consistent with the v5 balance.
enum BlasterType {
  pistol,
  smg,
  shotgun,
  sniper;

  String get label => switch (this) {
        BlasterType.pistol => 'Pistol',
        BlasterType.smg => 'SMG',
        BlasterType.shotgun => 'Shotgun',
        BlasterType.sniper => 'Sniper',
      };

  String get role => switch (this) {
        BlasterType.pistol => 'Balanced • 10 dmg',
        BlasterType.smg => 'Fast • 6 dmg',
        BlasterType.shotgun => 'Spread • close 24',
        BlasterType.sniper => 'Slow • 34 dmg',
      };

  /// Wave-mode bot damage (bot-HP units).
  int get damage => switch (this) {
        BlasterType.pistol => 1,
        BlasterType.smg => 1,
        BlasterType.shotgun => 2,
        BlasterType.sniper => 3,
      };

  /// Duel body-shot HP damage. Shotgun value is the mid-range figure;
  /// use [duelDamageAt] for distance falloff.
  int get duelDamage => switch (this) {
        BlasterType.pistol => 10,
        BlasterType.smg => 6,
        BlasterType.shotgun => 16,
        BlasterType.sniper => 34,
      };

  int get headshotDamage => switch (this) {
        BlasterType.pistol => 25,
        BlasterType.smg => 12,
        BlasterType.shotgun => 24,
        BlasterType.sniper => 100, // the one allowed one-shot: head only
      };

  /// HP damage for one landed duel shot. Shotgun spread is devastating
  /// up close and weak far away; unknown distance uses the mid value so
  /// tagless fallback fights stay fair.
  int duelDamageAt({required bool headshot, double? distanceMeters}) {
    if (this == BlasterType.shotgun && !headshot) {
      final d = distanceMeters;
      if (d == null || !d.isFinite || d <= 0) return duelDamage;
      if (d <= 2.0) return 24;
      if (d <= 4.0) return 16;
      return 10;
    }
    return headshot ? headshotDamage : duelDamage;
  }

  int get cooldownMs => switch (this) {
        BlasterType.pistol => 300,
        BlasterType.smg => 110,
        BlasterType.shotgun => 850,
        BlasterType.sniper => 1400,
      };

  int get magazineSize => switch (this) {
        BlasterType.pistol => 12,
        BlasterType.smg => 30,
        BlasterType.shotgun => 6,
        BlasterType.sniper => 5,
      };

  int get reloadMs => switch (this) {
        BlasterType.pistol => 1100,
        BlasterType.smg => 1400,
        BlasterType.shotgun => 2000,
        BlasterType.sniper => 2200,
      };

  /// Extra heading-cone / aim tolerance in degrees: shotgun spread is
  /// forgiving, sniper demands a steadier aim.
  double get hitBonusDegrees => switch (this) {
        BlasterType.pistol => 0.0,
        BlasterType.smg => 2.0,
        BlasterType.shotgun => 12.0,
        BlasterType.sniper => -10.0,
      };

  int get colorArgb => switch (this) {
        BlasterType.pistol => 0xFF34FFA0,
        BlasterType.smg => 0xFF38BDF8,
        BlasterType.shotgun => 0xFFFACC15,
        BlasterType.sniper => 0xFFFF6B9D,
      };

  /// Parses a persisted/wire name, mapping v5 gun names to their closest
  /// v6 equivalent so old settings never break.
  static BlasterType fromName(String? name) => switch (name) {
        'smg' => BlasterType.smg,
        'shotgun' || 'scatterArc' => BlasterType.shotgun,
        'sniper' || 'viperBurst' => BlasterType.sniper,
        _ => BlasterType.pistol, // pistol, m416Pulse, unknown
      };
}
