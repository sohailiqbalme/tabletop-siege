import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/settings.dart';
import '../theme/siege_theme.dart';

/// Commercial-grade animated transition screen used before entering a match.
///
/// Displays the selected arena map, operator, equipped weapon, and a tactical
/// tip while warming the target screen transition cleanly.
class MatchLoadingScreen extends StatefulWidget {
  const MatchLoadingScreen({
    super.key,
    required this.destination,
    required this.modeTitle,
    this.duration = const Duration(milliseconds: 850),
  });

  final Widget destination;
  final String modeTitle;
  final Duration duration;

  @override
  State<MatchLoadingScreen> createState() => _MatchLoadingScreenState();
}

class _MatchLoadingScreenState extends State<MatchLoadingScreen>
    with SingleTickerProviderStateMixin {
  static const List<String> _tips = <String>[
    'Hold steady and aim at center mass — headshots deal bonus damage.',
    'Keep physical cover between you and enemy line of fire.',
    'Reload behind cover before engaging the next wave.',
    'Switch to Shotgun up close or Sniper for long-range precision.',
  ];

  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: widget.duration,
  )..forward();
  Timer? _navTimer;

  @override
  void initState() {
    super.initState();
    _navTimer = Timer(widget.duration, () {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(siegeRoute<void>(widget.destination));
    });
  }

  @override
  void dispose() {
    _navTimer?.cancel();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = Settings.current;
    final op = s.operator;
    final map = s.map;
    final tip = _tips[DateTime.now().second % _tips.length];

    return Scaffold(
      body: SiegeBackdrop(
        accent: map.accent,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SiegeBadge(label: 'DEPLOYING', color: map.accent),
                    const Spacer(),
                    SiegeBadge(
                      label: map.name,
                      color: SiegeColors.textSecondary,
                      icon: map.icon,
                    ),
                  ],
                ),
                const Spacer(),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset('assets/images/logo.png', height: 64),
                      const SizedBox(height: 16),
                      Text(
                        widget.modeTitle.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.2,
                          color: SiegeColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${map.name}  •  ${op.callsign}  •  ${s.blaster.label.toUpperCase()}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: map.accent,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                SiegePanel(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(Icons.tips_and_updates,
                          color: SiegeColors.amber, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          tip,
                          style: const TextStyle(
                            color: SiegeColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                AnimatedBuilder(
                  animation: _progress,
                  builder: (_, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _progress.value,
                          minHeight: 6,
                          backgroundColor: SiegeColors.elevated,
                          valueColor: AlwaysStoppedAnimation<Color>(map.accent),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'LOADING ASSETS… ${(_progress.value * 100).round()}%',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.2,
                          color: SiegeColors.textMuted,
                        ),
                      ),
                    ],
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
