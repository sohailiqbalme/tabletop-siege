import 'package:material_ui/material_ui.dart';

import '../game/loadout_data.dart';
import '../services/settings.dart';
import '../theme/siege_theme.dart';
import 'loadout_screen.dart';
import 'registration_screen.dart';

/// Player profile, editable call sign, rank progression, and real career stats.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final Settings _s = Settings.current;
  late final TextEditingController _name =
      TextEditingController(text: _s.callSign);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _saveName() {
    final trimmed = _name.text.trim().toUpperCase();
    if (trimmed.isEmpty) return;
    setState(() => _s.callSign = trimmed);
    _s.save();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Call sign updated')),
    );
  }

  Future<void> _confirmResetStats() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Career Stats?'),
        content: const Text(
          'This clears your recorded matches, wins, kills, and best score.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: SiegeColors.crimson),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('RESET'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(_s.resetStats);
    }
  }

  @override
  Widget build(BuildContext context) {
    final op = _s.operator;
    final map = _s.map;
    final winPct = '${(_s.winRate * 100).round()}%';

    return Scaffold(
      appBar: AppBar(title: const Text('PROFILE')),
      body: SiegeBackdrop(
        accent: op.color,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SiegePanel(
                borderColor: op.color.withValues(alpha: 0.6),
                child: Row(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: op.color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: op.color, width: 2),
                      ),
                      child: Icon(op.icon, color: op.color, size: 32),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _s.callSign,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            children: [
                              SiegeBadge(label: _s.rankTitle, color: SiegeColors.amber),
                              SiegeBadge(label: op.callsign, color: op.color),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const SiegeSectionHeader('CALL SIGN'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _name,
                      maxLength: 16,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                        border: OutlineInputBorder(),
                        counterText: '',
                      ),
                      onSubmitted: (_) => _saveName(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saveName,
                    child: const Text('SAVE'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const SiegeSectionHeader('CAREER STATS'),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.0,
                children: [
                  _StatCard('MATCHES', '${_s.matchesPlayed}', SiegeColors.cyan),
                  _StatCard('WIN RATE', winPct, SiegeColors.emerald),
                  _StatCard('TOTAL KILLS', '${_s.totalKills}', SiegeColors.crimson),
                  _StatCard('BEST SCORE', '${_s.bestScore}', SiegeColors.amber),
                ],
              ),
              const SizedBox(height: 16),
              const SiegeSectionHeader('PREFERRED ARENA'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in ArenaMap.all)
                    ChoiceChip(
                      avatar: Icon(m.icon, size: 16, color: m.accent),
                      label: Text(m.name),
                      selected: _s.arenaMapIndex == m.index,
                      onSelected: (_) {
                        setState(() => _s.arenaMapIndex = m.index);
                        _s.save();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const SiegeSectionHeader('EQUIPPED LOADOUT'),
              const SizedBox(height: 8),
              SiegePanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_s.blaster.label.toUpperCase()} • ${_s.skin.label}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        SiegeBadge(label: map.name, color: map.accent),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              await Navigator.push(
                                context,
                                siegeRoute<void>(const LoadoutScreen()),
                              );
                              if (mounted) setState(() {});
                            },
                            icon: const Icon(Icons.inventory_2, size: 16),
                            label: const Text('EDIT LOADOUT'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              siegeRoute<void>(const RegistrationScreen()),
                            ),
                            icon: const Icon(Icons.qr_code_2, size: 16),
                            label: const Text('AR TAG'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: _confirmResetStats,
                icon: const Icon(Icons.delete_outline, color: SiegeColors.crimson),
                label: const Text(
                  'RESET CAREER STATS',
                  style: TextStyle(color: SiegeColors.crimson),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SiegePanel(
      padding: const EdgeInsets.all(10),
      borderColor: color.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: SiegeColors.textMuted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
