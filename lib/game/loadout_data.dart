import 'package:material_ui/material_ui.dart';

/// Playable tactical operator profiles selectable in Loadout & Profile.
class SiegeOperator {
  const SiegeOperator({
    required this.index,
    required this.callsign,
    required this.role,
    required this.perk,
    required this.color,
    required this.icon,
  });

  final int index;
  final String callsign;
  final String role;
  final String perk;
  final Color color;
  final IconData icon;

  static const List<SiegeOperator> all = <SiegeOperator>[
    SiegeOperator(
      index: 0,
      callsign: 'VANGUARD',
      role: 'Assault',
      perk: 'Balanced tactical visor & fast target acquisition',
      color: Color(0xFFF59E0B),
      icon: Icons.security,
    ),
    SiegeOperator(
      index: 1,
      callsign: 'GHOST',
      role: 'Recon',
      perk: 'High-contrast cyan optics for low-light rooms',
      color: Color(0xFF38BDF8),
      icon: Icons.visibility,
    ),
    SiegeOperator(
      index: 2,
      callsign: 'TITAN',
      role: 'Breacher',
      perk: 'Heavy armor frame & reinforced shield styling',
      color: Color(0xFF10B981),
      icon: Icons.shield,
    ),
    SiegeOperator(
      index: 3,
      callsign: 'VALKYRIE',
      role: 'Marksman',
      perk: 'Precision crimson reticle & elevated lock cue',
      color: Color(0xFFEF4444),
      icon: Icons.gps_fixed,
    ),
  ];

  static SiegeOperator byIndex(int idx) => all[idx.clamp(0, all.length - 1)];
}

/// Real weapon finishes that customize tracer, muzzle, and loadout preview colors.
class WeaponSkin {
  const WeaponSkin({
    required this.index,
    required this.label,
    required this.color,
    required this.description,
  });

  final int index;
  final String label;
  final Color color;
  final String description;

  static const List<WeaponSkin> all = <WeaponSkin>[
    WeaponSkin(
      index: 0,
      label: 'STANDARD',
      color: Color(0xFF34FFA0),
      description: 'Factory tactical finish',
    ),
    WeaponSkin(
      index: 1,
      label: 'CARBON',
      color: Color(0xFF94A3B8),
      description: 'Matte stealth composite',
    ),
    WeaponSkin(
      index: 2,
      label: 'APEX GOLD',
      color: Color(0xFFF59E0B),
      description: 'Brushed tournament alloy',
    ),
    WeaponSkin(
      index: 3,
      label: 'CRIMSON',
      color: Color(0xFFEF4444),
      description: 'Redline assault coating',
    ),
  ];

  static WeaponSkin byIndex(int idx) => all[idx.clamp(0, all.length - 1)];
}

/// Selectable arena themes reflected in lobby, loading screen, and fallback grid.
class ArenaMap {
  const ArenaMap({
    required this.index,
    required this.name,
    required this.subtitle,
    required this.background,
    required this.gridColor,
    required this.accent,
    required this.icon,
  });

  final int index;
  final String name;
  final String subtitle;
  final Color background;
  final Color gridColor;
  final Color accent;
  final IconData icon;

  static const List<ArenaMap> all = <ArenaMap>[
    ArenaMap(
      index: 0,
      name: 'TABLETOP GRID',
      subtitle: 'Balanced close-quarters tactical floor',
      background: Color(0xFF0A1220),
      gridColor: Color(0x2234FFA0),
      accent: Color(0xFF10B981),
      icon: Icons.grid_4x4,
    ),
    ArenaMap(
      index: 1,
      name: 'NIGHT CITADEL',
      subtitle: 'High-contrast urban rooftop sector',
      background: Color(0xFF070C18),
      gridColor: Color(0x2838BDF8),
      accent: Color(0xFF38BDF8),
      icon: Icons.apartment,
    ),
    ArenaMap(
      index: 2,
      name: 'DESERT OUTPOST',
      subtitle: 'Open-lane amber canyon range',
      background: Color(0xFF14100A),
      gridColor: Color(0x26F59E0B),
      accent: Color(0xFFF59E0B),
      icon: Icons.terrain,
    ),
  ];

  static ArenaMap byIndex(int idx) => all[idx.clamp(0, all.length - 1)];
}
