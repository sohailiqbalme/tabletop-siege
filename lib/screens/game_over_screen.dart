import 'package:flutter/material.dart';

import '../game/siege_game.dart';

/// Displays win/loss status, final score, wave reached, and replay controls.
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
    final Color accent = result.victory
        ? const Color(0xFF34FFA0)
        : const Color(0xFFFF5252);
    final String heading = result.victory ? 'VICTORY!' : 'BASE DESTROYED';
    final String subheading = result.victory
        ? 'All 3 waves cleared. Perimeter secure.'
        : 'The siege broke through your defenses.';

    return Scaffold(
      backgroundColor: const Color(0xFF0B1220),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const SizedBox(height: 16),
              Column(
                children: <Widget>[
                  Icon(
                    result.victory ? Icons.emoji_events : Icons.shield_outlined,
                    size: 76,
                    color: accent,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    heading,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: accent,
                      fontSize: 32,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2.0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    subheading,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFCBD5E1),
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF162238),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: accent, width: 1.5),
                    ),
                    child: Column(
                      children: <Widget>[
                        _StatRow(
                          label: 'FINAL SCORE',
                          value: '${result.score}',
                        ),
                        const Divider(color: Color(0xFF334155), height: 24),
                        _StatRow(
                          label: 'WAVE REACHED',
                          value: '${result.waveReached} / 3',
                        ),
                        const Divider(color: Color(0xFF334155), height: 24),
                        _StatRow(
                          label: 'TARGETS DESTROYED',
                          value: '${result.enemiesDefeated}',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ElevatedButton(
                    onPressed: onRestart ??
                        () => Navigator.of(context).pushReplacementNamed('/game'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF34FFA0),
                      foregroundColor: const Color(0xFF07131A),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'RESTART',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.6,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: onHome ??
                        () => Navigator.of(context).pushReplacementNamed('/'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF64748B)),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'HOME',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ],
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
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }
}
