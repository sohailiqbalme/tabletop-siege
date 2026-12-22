import 'package:material_ui/material_ui.dart';

import '../game/siege_game.dart';
import '../services/settings.dart';
import '../theme/siege_theme.dart';

/// Displays win/loss status, final score, wave reached, career rank, and replay controls.
class GameOverScreen extends StatelessWidget {
  const GameOverScreen({
    super.key,
    required this.result,
    this.onRestart,
    this.onHome,
  });

  final GameResult result;
  final VoidCallback? onRestart;
  final VoidCallback? onHome;

  @override
  Widget build(BuildContext context) {
    final s = Settings.current;
    final Color accent =
        result.victory ? SiegeColors.emerald : SiegeColors.crimson;
    final String heading = result.victory ? 'VICTORY!' : 'BASE DESTROYED';
    final String subheading = result.victory
        ? 'All 3 waves cleared. Perimeter secure.'
        : 'The siege broke through your defenses.';

    return Scaffold(
      body: SiegeBackdrop(
        accent: accent,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: ListView(
              children: <Widget>[
                const SizedBox(height: 8),
                Center(
                  child: SiegeBadge(
                    label: '${s.callSign} • ${s.rankTitle}',
                    color: accent,
                  ),
                ),
                const SizedBox(height: 18),
                Column(
                  children: <Widget>[
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                        border: Border.all(color: accent, width: 2),
                      ),
                      child: Icon(
                        result.victory
                            ? Icons.emoji_events
                            : Icons.shield_outlined,
                        size: 46,
                        color: accent,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      heading,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: accent,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subheading,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: SiegeColors.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 24),
                    SiegePanel(
                      borderColor: accent.withValues(alpha: 0.55),
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        children: <Widget>[
                          _StatRow(
                            label: 'FINAL SCORE',
                            value: '${result.score}',
                            valueColor: SiegeColors.amber,
                          ),
                          const Divider(height: 22),
                          _StatRow(
                            label: 'WAVE REACHED',
                            value: '${result.waveReached} / 3',
                          ),
                          const Divider(height: 22),
                          _StatRow(
                            label: 'TARGETS DESTROYED',
                            value: '${result.enemiesDefeated}',
                          ),
                          const Divider(height: 22),
                          _StatRow(
                            label: 'ARENA',
                            value: s.map.name,
                            valueColor: s.map.accent,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: onRestart ??
                      () => Navigator.of(context).pushReplacementNamed('/game'),
                  style: FilledButton.styleFrom(
                    backgroundColor: SiegeColors.amber,
                    foregroundColor: const Color(0xFF0A0D12),
                    minimumSize: const Size.fromHeight(52),
                  ),
                  icon: const Icon(Icons.replay),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'RESTART',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.8,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onHome ??
                      () => Navigator.of(context).popUntil((r) => r.isFirst),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                  ),
                  icon: const Icon(Icons.home),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'HOME',
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  const _StatRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              color: SiegeColors.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor ?? SiegeColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
