import 'package:material_ui/material_ui.dart';
import '../game/blaster.dart';
import '../game/game_mode.dart';
import '../services/aim_service.dart';
import '../services/settings.dart';
import 'arena_calibration_screen.dart';
import 'diagnostics_screen.dart';
import 'game_screen.dart';
import 'registration_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final s = Settings.current;
  void change(VoidCallback f) {
    setState(f);
    s.save();
  }

  Widget option(String text, bool value, ValueChanged<bool> apply) =>
      SwitchListTile(
          title: Text(text),
          value: value,
          onChanged: (v) => change(() => apply(v)));

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('AIM MODE',
            style: TextStyle(
                fontSize: 12, letterSpacing: 1.1, color: Color(0xFF94A3B8))),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final mode in AimMode.values)
            ChoiceChip(
                label: Text(mode.label),
                selected: mode == s.mode,
                onSelected: (_) => change(() => s.mode = mode))
        ]),
        const SizedBox(height: 6),
        const Text(
            'Gyro tracks turns. In Touch, hold still and swipe the scene. A turn alone won’t keep a target fixed to your table.'),
        const SizedBox(height: 12),
        const Text('BLASTER LOADOUT',
            style: TextStyle(
                fontSize: 12, letterSpacing: 1.1, color: Color(0xFF94A3B8))),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final blaster in BlasterType.values)
            ChoiceChip(
                label: Text('${blaster.label} (${blaster.role})'),
                selected: blaster == s.blaster,
                onSelected: (_) => change(() => s.blaster = blaster))
        ]),
        const SizedBox(height: 12),
        const Text('PREFERRED MODE',
            style: TextStyle(
                fontSize: 12, letterSpacing: 1.1, color: Color(0xFF94A3B8))),
        const SizedBox(height: 6),
        Wrap(spacing: 8, children: [
          for (final gm in GameMode.values)
            ChoiceChip(
                label: Text(gm.label),
                selected: gm == s.gameMode,
                onSelected: (_) => change(() => s.gameMode = gm))
        ]),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            FilledButton.icon(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const GameScreen(practice: true))),
                icon: const Icon(Icons.timer),
                label: const Text('20s training')),
            OutlinedButton.icon(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const DiagnosticsScreen())),
                icon: const Icon(Icons.memory),
                label: const Text('Diagnostics')),
            OutlinedButton.icon(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const RegistrationScreen())),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Register tag')),
            OutlinedButton.icon(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                        builder: (_) => const ArenaCalibrationScreen())),
                icon: const Icon(Icons.grid_on),
                label: const Text('Arena & cover')),
          ],
        ),
        const SizedBox(height: 12),
        Text('Aim sensitivity  ${s.sensitivity.toStringAsFixed(1)}× (applies live in duel)'),
        Slider(
            value: s.sensitivity,
            min: .5,
            max: 2,
            divisions: 15,
            onChanged: (v) => setState(() => s.sensitivity = v),
            onChangeEnd: (_) => s.save()),
        Text('Master volume  ${(s.masterVolume * 100).round()}%'),
        Slider(
            value: s.masterVolume,
            min: 0,
            max: 1,
            onChanged: (v) => setState(() => s.masterVolume = v),
            onChangeEnd: (_) => s.save()),
        Text('Effects volume  ${(s.effectsVolume * 100).round()}%'),
        Slider(
            value: s.effectsVolume,
            min: 0,
            max: 1,
            onChanged: (v) => setState(() => s.effectsVolume = v),
            onChangeEnd: (_) => s.save()),
        Text('Music volume  ${(s.musicVolume * 100).round()}%'),
        Slider(
            value: s.musicVolume,
            min: 0,
            max: 1,
            onChanged: (v) => setState(() => s.musicVolume = v),
            onChangeEnd: (_) => s.save()),
        Text('AprilTag detection FPS  ${s.detectionFps} Hz'),
        Slider(
            value: s.detectionFps.toDouble(),
            min: 4,
            max: 24,
            divisions: 20,
            onChanged: (v) => setState(() => s.detectionFps = v.round()),
            onChangeEnd: (_) => s.save()),
        option('Mute all audio', s.audioMuted, (v) => s.audioMuted = v),
        option('Sound enabled', s.sound, (v) => s.sound = v),
        option('Invert vertical', s.invert, (v) => s.invert = v),
        option('Left-handed AIM/FIRE swap (duel)', s.mirror, (v) => s.mirror = v),
        option('Haptics (vibrate on hit/fire)', s.haptic, (v) => s.haptic = v),
        option('Reduced flash / damage effects (safety)', s.reducedFlash,
            (v) => s.reducedFlash = v),
        option('Low graphics (Lite mode)', s.low, (v) => s.low = v),
        option('Battery saver (8 Hz vision)', s.batterySaver,
            (v) => s.batterySaver = v),
        option('Registered cover barriers', s.coverEnabled,
            (v) => s.coverEnabled = v),
        option('Clap shield • solo microphone', s.clap, (v) => s.clap = v),
        option('Use grid instead of camera', s.arena, (v) => s.arena = v),
        const SizedBox(height: 12),
        const Text('PLAY SAFE',
            style: TextStyle(
                fontSize: 12, letterSpacing: 1.1, color: Color(0xFF94A3B8))),
        const SizedBox(height: 6),
        const Text(
            'Clear the floor, stand in one spot and turn — do not walk or run '
            'while aiming. Aim only at players in the game, agree a stop word, '
            'and take breaks if the phone gets hot. Offline LAN only: no '
            'account, and no data leaves your phones.'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => change(s.resetToDefaults),
          icon: const Icon(Icons.restore),
          label: const Text('Reset settings to defaults'),
        ),
      ])));
}
