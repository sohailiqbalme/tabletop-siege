import 'package:material_ui/material_ui.dart';

import '../game/blaster.dart';
import '../game/game_mode.dart';
import '../game/loadout_data.dart';
import '../services/aim_service.dart';
import '../services/settings.dart';
import '../services/sound_engine.dart';
import '../theme/siege_theme.dart';
import 'arena_calibration_screen.dart';
import 'diagnostics_screen.dart';
import 'game_screen.dart';
import 'registration_screen.dart';

/// Polished, categorized Settings screen covering graphics, display,
/// resolution, fullscreen, controls, camera, audio, safety, and reset.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final s = Settings.current;
  final SoundEngine _sound = SoundEngine();
  int _tab = 0; // 0=Controls, 1=Graphics, 2=Audio, 3=System

  @override
  void initState() {
    super.initState();
    _sound.preload();
  }

  @override
  void dispose() {
    _sound.dispose();
    super.dispose();
  }

  void change(VoidCallback f) {
    setState(f);
    s.save();
  }

  Widget _switchRow(String title, String subtitle, bool value,
          ValueChanged<bool> apply) =>
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
        subtitle: Text(subtitle,
            style:
                const TextStyle(color: SiegeColors.textMuted, fontSize: 11.5)),
        value: value,
        onChanged: (v) {
          change(() => apply(v));
          _sound.playSfx('siege/select.wav', volume: 0.45);
        },
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('SETTINGS')),
        body: SiegeBackdrop(
          child: SafeArea(
            child: Column(
              children: [
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Row(
                    children: [
                      for (final (i, label, icon) in [
                        (0, 'CONTROLS', Icons.gamepad),
                        (1, 'GRAPHICS', Icons.display_settings),
                        (2, 'AUDIO', Icons.volume_up),
                        (3, 'SYSTEM', Icons.build),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            avatar: Icon(icon, size: 15),
                            label: Text(label),
                            selected: _tab == i,
                            onSelected: (_) {
                              _sound.playSfx('siege/select.wav', volume: 0.45);
                              setState(() => _tab = i);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    children: switch (_tab) {
                      0 => _controlsTab(),
                      1 => _graphicsTab(),
                      2 => _audioTab(),
                      _ => _systemTab(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  List<Widget> _controlsTab() => [
        const SiegeSectionHeader('AIM & CAMERA'),
        const SizedBox(height: 8),
        SiegePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final mode in AimMode.values)
                  ChoiceChip(
                    label: Text(mode.label),
                    selected: mode == s.mode,
                    onSelected: (_) => change(() => s.mode = mode),
                  ),
              ]),
              const SizedBox(height: 12),
              Text(
                'Sensitivity  ${s.sensitivity.toStringAsFixed(1)}×',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Slider(
                value: s.sensitivity,
                min: .5,
                max: 2,
                divisions: 15,
                onChanged: (v) => setState(() => s.sensitivity = v),
                onChangeEnd: (_) => s.save(),
              ),
              Text(
                'AprilTag Vision Rate  ${s.detectionFps} Hz',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Slider(
                value: s.detectionFps.toDouble(),
                min: 4,
                max: 24,
                divisions: 20,
                onChanged: (v) => setState(() => s.detectionFps = v.round()),
                onChangeEnd: (_) => s.save(),
              ),
              _switchRow('Invert vertical aim', 'Flip up/down pitch input',
                  s.invert, (v) => s.invert = v),
              _switchRow('Left-handed HUD', 'Mirror AIM / FIRE layout in duel',
                  s.mirror, (v) => s.mirror = v),
              _switchRow('Haptic feedback', 'Vibrate on firing and confirmed hits',
                  s.haptic, (v) => s.haptic = v),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SiegeSectionHeader('DEFAULT WEAPON & MODE'),
        const SizedBox(height: 8),
        SiegePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final blaster in BlasterType.values)
                  ChoiceChip(
                    label: Text(blaster.label),
                    selected: blaster == s.blaster,
                    onSelected: (_) {
                      change(() => s.blaster = blaster);
                      _sound.playWeaponSwitch();
                    },
                  ),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final gm in GameMode.values)
                  ChoiceChip(
                    label: Text(gm.label),
                    selected: gm == s.gameMode,
                    onSelected: (_) => change(() => s.gameMode = gm),
                  ),
              ]),
            ],
          ),
        ),
      ];

  List<Widget> _graphicsTab() => [
        const SiegeSectionHeader('DISPLAY & QUALITY'),
        const SizedBox(height: 8),
        SiegePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Camera Analysis Resolution',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final res in [360, 480, 720])
                  ChoiceChip(
                    label: Text('${res}p'),
                    selected: s.cameraResHeight == res,
                    onSelected: (_) => change(() => s.cameraResHeight = res),
                  ),
              ]),
              const SizedBox(height: 12),
              const Text('Arena Grid Theme',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final m in ArenaMap.all)
                  ChoiceChip(
                    avatar: Icon(m.icon, size: 15, color: m.accent),
                    label: Text(m.name),
                    selected: s.arenaMapIndex == m.index,
                    onSelected: (_) => change(() => s.arenaMapIndex = m.index),
                  ),
              ]),
              const Divider(height: 20),
              _switchRow(
                'Fullscreen mode',
                'Immersive edge-to-edge gameplay display',
                s.fullscreen,
                (v) {
                  s.fullscreen = v;
                  s.applyFullscreen();
                },
              ),
              _switchRow(
                'Low graphics (Lite mode)',
                'Recommended for 2–3 GB RAM Android phones',
                s.low,
                (v) => s.low = v,
              ),
              _switchRow(
                'Battery saver',
                'Caps vision loop to 8 Hz to reduce heat',
                s.batterySaver,
                (v) => s.batterySaver = v,
              ),
              _switchRow(
                'Reduced flash effects',
                'Softer muzzle & damage flashes for comfort',
                s.reducedFlash,
                (v) => s.reducedFlash = v,
              ),
              _switchRow(
                'Use tactical grid instead of camera',
                'Camera-free fallback arena',
                s.arena,
                (v) => s.arena = v,
              ),
            ],
          ),
        ),
      ];

  List<Widget> _audioTab() => [
        const SiegeSectionHeader('AUDIO MIXER'),
        const SizedBox(height: 8),
        SiegePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _switchRow('Sound enabled', 'Master audio output toggle',
                  s.sound, (v) => s.sound = v),
              _switchRow('Mute all audio', 'Silence effects, engines & music',
                  s.audioMuted, (v) => s.audioMuted = v),
              const Divider(height: 16),
              Text('Master volume  ${(s.masterVolume * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Slider(
                value: s.masterVolume,
                min: 0,
                max: 1,
                onChanged: (v) => setState(() => s.masterVolume = v),
                onChangeEnd: (_) => s.save(),
              ),
              Text('Effects volume  ${(s.effectsVolume * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Slider(
                value: s.effectsVolume,
                min: 0,
                max: 1,
                onChanged: (v) => setState(() => s.effectsVolume = v),
                onChangeEnd: (_) => s.save(),
              ),
              Text('Music & ambience  ${(s.musicVolume * 100).round()}%',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              Slider(
                value: s.musicVolume,
                min: 0,
                max: 1,
                onChanged: (v) => setState(() => s.musicVolume = v),
                onChangeEnd: (_) => s.save(),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _sound.playWeaponFire(s.blaster),
                icon: const Icon(Icons.play_circle_outline),
                label: Text('TEST ${s.blaster.label.toUpperCase()} AUDIO'),
              ),
            ],
          ),
        ),
      ];

  List<Widget> _systemTab() => [
        const SiegeSectionHeader('TOOLS & AR SETUP'),
        const SizedBox(height: 8),
        SiegePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _switchRow(
                'Registered cover barriers',
                'Enable Level 2 obstacle occlusion checks',
                s.coverEnabled,
                (v) => s.coverEnabled = v,
              ),
              _switchRow(
                'Clap shield (solo mic)',
                'Trigger shield with loud clap in solo mode',
                s.clap,
                (v) => s.clap = v,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      siegeRoute<void>(const GameScreen(practice: true)),
                    ),
                    icon: const Icon(Icons.timer, size: 16),
                    label: const Text('20s Training'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      siegeRoute<void>(const DiagnosticsScreen()),
                    ),
                    icon: const Icon(Icons.memory, size: 16),
                    label: const Text('Diagnostics'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      siegeRoute<void>(const RegistrationScreen()),
                    ),
                    icon: const Icon(Icons.qr_code_2, size: 16),
                    label: const Text('Register tag'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      siegeRoute<void>(const ArenaCalibrationScreen()),
                    ),
                    icon: const Icon(Icons.grid_on, size: 16),
                    label: const Text('Arena & cover'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SiegeSectionHeader('PLAY SAFE'),
        const SizedBox(height: 8),
        const SiegePanel(
          child: Text(
            'Clear the floor, stand in one spot and turn — do not walk or run '
            'while aiming. Aim only at consenting players in the game, and '
            'take breaks if the phone warms up. Offline LAN only: zero account '
            'and zero data leaves your devices.',
            style: TextStyle(color: SiegeColors.textMuted, fontSize: 12),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () {
            change(s.resetToDefaults);
            s.applyFullscreen();
          },
          icon: const Icon(Icons.restore),
          label: const Text('RESET SETTINGS TO DEFAULTS'),
        ),
      ];
}
