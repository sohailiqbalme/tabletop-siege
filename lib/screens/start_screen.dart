import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/device_capability.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import '../theme/siege_theme.dart';
import 'diagnostics_screen.dart';
import 'game_screen.dart';
import 'loading_screen.dart';
import 'loadout_screen.dart';
import 'marker_ar_screen.dart';
import 'profile_screen.dart';
import 'room_screen.dart';
import 'settings_screen.dart';

/// Commercial-grade tactical Main Menu for Tabletop Siege.
///
/// Every button navigates to a real working system: Play, Multiplayer mode
/// picker, Loadout/Armory, Profile/Stats, Settings, and confirmed Exit.
class StartScreen extends StatefulWidget {
  const StartScreen({
    super.key,
    this.onPlay,
    this.controlModeLabel = 'GYRO OR TOUCH',
    this.soundEngine,
  });

  final VoidCallback? onPlay;
  final String controlModeLabel;
  final SoundEngine? soundEngine;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen>
    with SingleTickerProviderStateMixin {
  final Settings _s = Settings.current;
  late final SoundEngine _sound = widget.soundEngine ?? SoundEngine();
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  )..forward();
  QualityProfile? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    if (widget.soundEngine == null) {
      _sound.preload();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    if (widget.soundEngine == null) {
      _sound.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final caps = await DeviceCapabilityManager.instance.probe();
    if (!mounted) return;
    setState(() => _profile = caps.recommendedProfile);
  }

  Future<void> _push(Widget page) async {
    _sound.playSfx('siege/select.wav', volume: 0.6);
    await Navigator.push(context, siegeRoute<void>(page));
    if (mounted) setState(() {});
  }

  void _launchSolo() {
    _sound.playSfx('siege/ping.wav', volume: 0.7);
    if (widget.onPlay != null) {
      widget.onPlay!();
      return;
    }
    Navigator.push(
      context,
      siegeRoute<void>(
        const MatchLoadingScreen(
          modeTitle: 'SOLO DEFENSE',
          destination: GameScreen(),
        ),
      ),
    );
  }

  void _openMultiplayerSheet() {
    _sound.playSfx('siege/select.wav', volume: 0.6);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: SiegeColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: SiegeColors.borderBright,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SiegeSectionHeader('SELECT GAME MODE'),
              const SizedBox(height: 12),
              _ModeTile(
                icon: Icons.flash_on,
                color: SiegeColors.crimson,
                title: 'ROOM DUEL 2–4',
                subtitle: '1v1 / FFA / 2v2 camera combat • first to 3 rounds',
                onTap: () {
                  Navigator.pop(ctx);
                  _push(const RoomScreen(create: true, duel: true));
                },
              ),
              const SizedBox(height: 8),
              _ModeTile(
                icon: Icons.groups,
                color: SiegeColors.emerald,
                title: 'SQUAD DEFENSE',
                subtitle: 'Co-op 2–4 players vs armored starship waves (LAN)',
                onTap: () {
                  Navigator.pop(ctx);
                  _push(const RoomScreen(create: true));
                },
              ),
              const SizedBox(height: 8),
              _ModeTile(
                icon: Icons.radar,
                color: SiegeColors.cyan,
                title: 'JOIN NEARBY ROOM',
                subtitle: 'Connect over same Wi-Fi router or hotspot',
                onTap: () {
                  Navigator.pop(ctx);
                  _push(const RoomScreen(create: false));
                },
              ),
              const SizedBox(height: 8),
              _ModeTile(
                icon: Icons.qr_code_scanner,
                color: SiegeColors.amber,
                title: 'MARKER AR ARENA',
                subtitle: 'Precision AprilTag marker duel & cover barriers',
                onTap: () {
                  Navigator.pop(ctx);
                  _push(const MatchLoadingScreen(
                    modeTitle: 'MARKER AR',
                    destination: MarkerArScreen(),
                  ));
                },
              ),
              const SizedBox(height: 8),
              _ModeTile(
                icon: Icons.timer,
                color: SiegeColors.textSecondary,
                title: '20s AIM TRAINING',
                subtitle: 'Offline target practice & weapon feel drill',
                onTap: () {
                  Navigator.pop(ctx);
                  _push(const MatchLoadingScreen(
                    modeTitle: 'AIM TRAINING',
                    destination: GameScreen(practice: true),
                  ));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmExit() async {
    _sound.playSfx('siege/select.wav', volume: 0.55);
    final exit = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('EXIT GAME?'),
        content: const Text('Leave Tabletop Siege?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: SiegeColors.crimson),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('EXIT'),
          ),
        ],
      ),
    );
    if (exit == true) {
      await SystemNavigator.pop();
    }
  }

  void _toggleMute() {
    setState(() {
      final unmuted = _s.sound && !_s.audioMuted;
      _s.audioMuted = unmuted;
      if (!unmuted) _s.sound = true;
    });
    _s.save();
    _sound.syncVolumes(ambientActive: false);
    _sound.playSfx('siege/select.wav', volume: 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final op = _s.operator;
    final gun = _s.blaster;
    final map = _s.map;
    final muted = !_s.sound || _s.audioMuted;
    final gunColor = Color(_s.activeWeaponColorArgb);

    return Scaffold(
      body: SiegeBackdrop(
        accent: op.color,
        child: SafeArea(
          child: FadeTransition(
            opacity: CurvedAnimation(
              parent: _entrance,
              curve: Curves.easeOutCubic,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: ListView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  children: [
                    // ---- Top Status Bar ----
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _push(const ProfileScreen()),
                            child: SiegePanel(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              child: Row(
                                children: [
                                  Icon(op.icon, color: op.color, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${_s.callSign} • ${_s.rankTitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 0.9,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (_profile != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            flex: 0,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => _push(const DiagnosticsScreen()),
                              child: SiegeBadge(
                                label: _profile!.label,
                                color: SiegeColors.cyan,
                              ),
                            ),
                          ),
                        ],
                        IconButton(
                          tooltip: muted ? 'Unmute audio' : 'Mute audio',
                          onPressed: _toggleMute,
                          icon: Icon(
                            muted ? Icons.volume_off : Icons.volume_up,
                            color: muted
                                ? SiegeColors.textMuted
                                : SiegeColors.amber,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),

                    // ---- Hero Brand Lockup ----
                    Center(
                      child: Image.asset('assets/images/logo.png', height: 60),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'TABLETOP SIEGE',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.8,
                        color: SiegeColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.controlModeLabel,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.0,
                        color: SiegeColors.amber,
                      ),
                    ),
                    const SizedBox(height: 18),

                    // ---- Active Loadout & Arena Card ----
                    InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _push(const LoadoutScreen()),
                      child: SiegePanel(
                        borderColor: gunColor.withValues(alpha: 0.45),
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: gunColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: gunColor),
                              ),
                              child: Image.asset(
                                'assets/images/drone.png',
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${gun.label.toUpperCase()} • ${_s.skin.label}',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${gun.duelDamage} DMG • ${gun.magazineSize} MAG • ${gun.rpm} RPM',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: SiegeColors.textMuted,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      SiegeBadge(
                                        label: op.callsign,
                                        color: op.color,
                                      ),
                                      SiegeBadge(
                                        label: map.name,
                                        color: map.accent,
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                color: SiegeColors.textMuted),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // ---- Primary Commercial Menu Actions ----
                    FilledButton.icon(
                      onPressed: _launchSolo,
                      style: FilledButton.styleFrom(
                        backgroundColor: SiegeColors.amber,
                        foregroundColor: const Color(0xFF0A0D12),
                        minimumSize: const Size.fromHeight(56),
                      ),
                      icon: const Icon(Icons.play_arrow, size: 24),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'PLAY',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    FilledButton.tonalIcon(
                      onPressed: _openMultiplayerSheet,
                      style: FilledButton.styleFrom(
                        backgroundColor: SiegeColors.elevated,
                        foregroundColor: SiegeColors.textPrimary,
                        side: const BorderSide(color: SiegeColors.borderBright),
                        minimumSize: const Size.fromHeight(50),
                      ),
                      icon: const Icon(Icons.wifi_tethering,
                          color: SiegeColors.cyan),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'MULTIPLAYER',
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.6,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _MenuTileButton(
                            icon: Icons.inventory_2,
                            label: 'LOADOUT',
                            color: SiegeColors.amber,
                            onTap: () => _push(const LoadoutScreen()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MenuTileButton(
                            icon: Icons.person,
                            label: 'PROFILE',
                            color: SiegeColors.cyan,
                            onTap: () => _push(const ProfileScreen()),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _MenuTileButton(
                            icon: Icons.tune,
                            label: 'SETTINGS',
                            color: SiegeColors.textSecondary,
                            onTap: () => _push(const SettingsScreen()),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MenuTileButton(
                            icon: Icons.exit_to_app,
                            label: 'EXIT',
                            color: SiegeColors.crimson,
                            onTap: _confirmExit,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'OFFLINE LAN • NO ACCOUNT • PLAY IN A CLEAR AREA',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w700,
                        color: SiegeColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuTileButton extends StatelessWidget {
  const _MenuTileButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SiegePanel(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 8),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                    color: SiegeColors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SiegePanel(
        padding: const EdgeInsets.all(12),
        borderColor: color.withValues(alpha: 0.4),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: color),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      letterSpacing: 1.0,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: SiegeColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: SiegeColors.textMuted),
          ],
        ),
      ),
    );
  }
}
