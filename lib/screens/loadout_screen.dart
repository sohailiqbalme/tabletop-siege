import 'package:material_ui/material_ui.dart';

import '../game/blaster.dart';
import '../game/loadout_data.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import '../theme/siege_theme.dart';

/// Interactive Weapon Armory & Operator Loadout screen.
///
/// Every selection persists immediately to [Settings] and drives real combat
/// stats, tracer/reticle finish colors, firing audio, and reload speeds.
class LoadoutScreen extends StatefulWidget {
  const LoadoutScreen({super.key, this.soundEngine});
  final SoundEngine? soundEngine;

  @override
  State<LoadoutScreen> createState() => _LoadoutScreenState();
}

class _LoadoutScreenState extends State<LoadoutScreen> {
  final Settings _s = Settings.current;
  late final SoundEngine _sound = widget.soundEngine ?? SoundEngine();
  int _tab = 0; // 0 = Weapons, 1 = Operators
  late BlasterType _preview = _s.blaster;

  @override
  void initState() {
    super.initState();
    _sound.preload();
  }

  @override
  void dispose() {
    if (widget.soundEngine == null) _sound.dispose();
    super.dispose();
  }

  void _selectWeapon(BlasterType b) {
    setState(() => _preview = b);
    _sound.playSfx('siege/select.wav', volume: 0.65);
  }

  void _equipWeapon() {
    setState(() => _s.blaster = _preview);
    _s.save();
    _sound.playWeaponSwitch();
  }

  void _testFire() {
    _sound.playWeaponFire(_preview);
  }

  void _testReload() {
    _sound.playWeaponReload(_preview);
  }

  @override
  Widget build(BuildContext context) {
    final skin = _s.skin;
    final op = _s.operator;
    final weaponColor = _s.skinIndex == 0 ? Color(_preview.colorArgb) : skin.color;

    return Scaffold(
      appBar: AppBar(title: const Text('LOADOUT')),
      body: SiegeBackdrop(
        accent: _tab == 0 ? weaponColor : op.color,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _TabPill(
                        label: 'WEAPONS',
                        icon: Icons.gps_fixed,
                        selected: _tab == 0,
                        onTap: () {
                          _sound.playSfx('siege/select.wav', volume: 0.5);
                          setState(() => _tab = 0);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _TabPill(
                        label: 'OPERATORS',
                        icon: Icons.person,
                        selected: _tab == 1,
                        onTap: () {
                          _sound.playSfx('siege/select.wav', volume: 0.5);
                          setState(() => _tab = 1);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _tab == 0
                    ? _buildWeaponsTab(weaponColor)
                    : _buildOperatorsTab(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWeaponsTab(Color weaponColor) {
    final equipped = _s.blaster == _preview;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      children: [
        // Live Weapon Preview Showcase
        SiegePanel(
          borderColor: weaponColor.withValues(alpha: 0.6),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _preview.label.toUpperCase(),
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.8,
                          ),
                        ),
                        Text(
                          _preview.role.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                            color: weaponColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (equipped)
                    const SiegeBadge(
                      label: 'EQUIPPED',
                      color: SiegeColors.emerald,
                      icon: Icons.check_circle,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 86,
                child: CustomPaint(
                  painter: _WeaponSilhouettePainter(
                    blaster: _preview,
                    accent: weaponColor,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _StatBar(
                label: 'DAMAGE',
                value: _preview.duelDamage / 40.0,
                trailing: '${_preview.duelDamage} / ${_preview.headshotDamage} HS',
                color: SiegeColors.crimson,
              ),
              _StatBar(
                label: 'FIRE RATE',
                value: (_preview.rpm / 600.0).clamp(0.0, 1.0),
                trailing: '${_preview.rpm} RPM',
                color: SiegeColors.amber,
              ),
              _StatBar(
                label: 'MAGAZINE',
                value: (_preview.magazineSize / 30.0).clamp(0.0, 1.0),
                trailing: '${_preview.magazineSize} RDS',
                color: SiegeColors.cyan,
              ),
              _StatBar(
                label: 'RELOAD',
                value: (1.0 - (_preview.reloadMs - 900) / 1700.0).clamp(0.15, 1.0),
                trailing: '${(_preview.reloadMs / 1000.0).toStringAsFixed(1)}s',
                color: SiegeColors.emerald,
              ),
              _StatBar(
                label: 'CONTROL',
                value: (1.0 - _preview.recoilKick / 26.0).clamp(0.1, 1.0),
                trailing: _preview.pelletCount > 1
                    ? '${_preview.pelletCount} PELLETS'
                    : (_preview.isAutomatic ? 'AUTO' : 'SEMI'),
                color: weaponColor,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _testFire,
                      icon: const Icon(Icons.volume_up, size: 16),
                      label: const Text('TEST FIRE'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _testReload,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('RELOAD SFX'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: equipped ? null : _equipWeapon,
                style: FilledButton.styleFrom(
                  backgroundColor: SiegeColors.amber,
                  foregroundColor: const Color(0xFF0A0D12),
                  minimumSize: const Size.fromHeight(46),
                ),
                icon: Icon(equipped ? Icons.check : Icons.flash_on),
                label: Text(equipped ? 'EQUIPPED' : 'EQUIP ${_preview.label.toUpperCase()}'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SiegeSectionHeader('ARSENAL'),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.7,
          children: [
            for (final b in BlasterType.values)
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _selectWeapon(b),
                child: SiegePanel(
                  padding: const EdgeInsets.all(10),
                  borderColor: _preview == b
                      ? weaponColor
                      : (_s.blaster == b
                          ? SiegeColors.emerald.withValues(alpha: 0.65)
                          : SiegeColors.border),
                  backgroundColor:
                      _preview == b ? SiegeColors.elevated : SiegeColors.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              b.label.toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ),
                          if (_s.blaster == b)
                            const Icon(Icons.check_circle,
                                size: 14, color: SiegeColors.emerald),
                        ],
                      ),
                      Text(
                        '${b.duelDamage} DMG • ${b.magazineSize} MAG • ${b.rpm} RPM',
                        style: const TextStyle(
                          fontSize: 10,
                          color: SiegeColors.textMuted,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const SiegeSectionHeader('WEAPON FINISH'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final skin in WeaponSkin.all)
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: skin.color, radius: 7),
                label: Text(skin.label),
                selected: _s.skinIndex == skin.index,
                onSelected: (_) {
                  setState(() => _s.skinIndex = skin.index);
                  _s.save();
                  _sound.playSfx('siege/select.wav', volume: 0.55);
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildOperatorsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
      children: [
        const SiegeSectionHeader('SELECT OPERATOR'),
        const SizedBox(height: 10),
        for (final op in SiegeOperator.all)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                setState(() => _s.operatorIndex = op.index);
                _s.save();
                _sound.playSfx('siege/ping.wav', volume: 0.65);
              },
              child: SiegePanel(
                borderColor: _s.operatorIndex == op.index
                    ? op.color
                    : SiegeColors.border,
                backgroundColor: _s.operatorIndex == op.index
                    ? SiegeColors.elevated
                    : SiegeColors.card,
                child: Row(
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: op.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: op.color, width: 1.8),
                      ),
                      child: Icon(op.icon, color: op.color, size: 28),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                op.callsign,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 1.4,
                                ),
                              ),
                              const SizedBox(width: 8),
                              SiegeBadge(
                                  label: op.role.toUpperCase(), color: op.color),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            op.perk,
                            style: const TextStyle(
                              fontSize: 12,
                              color: SiegeColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _s.operatorIndex == op.index
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: _s.operatorIndex == op.index
                          ? op.color
                          : SiegeColors.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        height: 42,
        decoration: BoxDecoration(
          color: selected ? SiegeColors.amber : SiegeColors.card,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
              color: selected ? SiegeColors.amber : SiegeColors.border),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16,
                color: selected
                    ? const Color(0xFF0A0D12)
                    : SiegeColors.textSecondary),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.1,
                color: selected
                    ? const Color(0xFF0A0D12)
                    : SiegeColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatBar extends StatelessWidget {
  const _StatBar({
    required this.label,
    required this.value,
    required this.trailing,
    required this.color,
  });

  final String label;
  final double value;
  final String trailing;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
                color: SiegeColors.textMuted,
              ),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: value.clamp(0.0, 1.0),
                minHeight: 7,
                backgroundColor: SiegeColors.elevated,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 74,
            child: Text(
              trailing,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w900,
                color: SiegeColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Crisp custom tactical silhouette painter for each of the 4 guns.
class _WeaponSilhouettePainter extends CustomPainter {
  _WeaponSilhouettePainter({required this.blaster, required this.accent});
  final BlasterType blaster;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = const Color(0xFF1F2D44);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = accent;
    final glow = Paint()
      ..color = accent.withValues(alpha: 0.25)
      ..strokeWidth = 1;

    final cy = size.height * 0.48;
    // Subtle blueprint baseline.
    canvas.drawLine(Offset(12, cy + 28), Offset(size.width - 12, cy + 28), glow);

    final Path path = Path();
    switch (blaster) {
      case BlasterType.pistol:
        final cx = size.width * 0.5;
        path
          ..moveTo(cx - 48, cy - 12)
          ..lineTo(cx + 58, cy - 12)
          ..lineTo(cx + 58, cy + 4)
          ..lineTo(cx + 8, cy + 4)
          ..lineTo(cx - 12, cy + 32)
          ..lineTo(cx - 34, cy + 32)
          ..lineTo(cx - 24, cy + 4)
          ..lineTo(cx - 48, cy + 4)
          ..close();
      case BlasterType.smg:
        final cx = size.width * 0.5;
        path
          ..moveTo(cx - 88, cy - 10)
          ..lineTo(cx - 56, cy - 10)
          ..lineTo(cx - 48, cy - 16)
          ..lineTo(cx + 54, cy - 16)
          ..lineTo(cx + 54, cy - 6)
          ..lineTo(cx + 86, cy - 6)
          ..lineTo(cx + 86, cy + 2)
          ..lineTo(cx + 22, cy + 4)
          ..lineTo(cx + 26, cy + 34)
          ..lineTo(cx + 12, cy + 34)
          ..lineTo(cx + 6, cy + 6)
          ..lineTo(cx - 24, cy + 6)
          ..lineTo(cx - 32, cy + 30)
          ..lineTo(cx - 48, cy + 30)
          ..lineTo(cx - 44, cy + 6)
          ..lineTo(cx - 88, cy + 6)
          ..close();
      case BlasterType.shotgun:
        final cx = size.width * 0.5;
        path
          ..moveTo(cx - 108, cy + 2)
          ..lineTo(cx - 52, cy - 12)
          ..lineTo(cx + 112, cy - 12)
          ..lineTo(cx + 112, cy - 2)
          ..lineTo(cx + 42, cy - 2)
          ..lineTo(cx + 42, cy + 9)
          ..lineTo(cx - 16, cy + 9)
          ..lineTo(cx - 34, cy + 22)
          ..lineTo(cx - 108, cy + 24)
          ..close();
      case BlasterType.sniper:
        final cx = size.width * 0.5;
        path
          ..moveTo(cx - 120, cy - 4)
          ..lineTo(cx - 54, cy - 10)
          ..lineTo(cx - 24, cy - 24)
          ..lineTo(cx + 24, cy - 24)
          ..lineTo(cx + 30, cy - 10)
          ..lineTo(cx + 124, cy - 10)
          ..lineTo(cx + 124, cy - 3)
          ..lineTo(cx + 50, cy - 3)
          ..lineTo(cx + 50, cy + 7)
          ..lineTo(cx - 6, cy + 7)
          ..lineTo(cx - 12, cy + 28)
          ..lineTo(cx - 28, cy + 28)
          ..lineTo(cx - 24, cy + 7)
          ..lineTo(cx - 58, cy + 7)
          ..lineTo(cx - 120, cy + 18)
          ..close();
    }
    canvas.drawPath(path, fill);
    canvas.drawPath(path, edge);
  }

  @override
  bool shouldRepaint(covariant _WeaponSilhouettePainter old) =>
      old.blaster != blaster || old.accent != accent;
}
