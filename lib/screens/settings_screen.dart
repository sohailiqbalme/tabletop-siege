import 'package:material_ui/material_ui.dart';
import '../game/blaster.dart';
import '../services/aim_service.dart';
import '../services/settings.dart';
import 'diagnostics_screen.dart';
import 'game_screen.dart';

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
        const SizedBox(height: 10),
        TweenAnimationBuilder<double>(
            duration: const Duration(seconds: 2),
            tween: Tween(begin: 1, end: 0),
            builder: (_, v, child) =>
                Align(alignment: Alignment(v, 0), child: child),
            child: Image.asset('assets/images/drone.png', height: 72)),
        FilledButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const GameScreen(practice: true))),
            icon: const Icon(Icons.timer),
            label: const Text('20-second training')),
        const SizedBox(height: 6),
        OutlinedButton.icon(
            onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => const DiagnosticsScreen())),
            icon: const Icon(Icons.memory),
            label: const Text('Device diagnostics & profile')),
        const SizedBox(height: 8),
        Text('Sensitivity  ${s.sensitivity.toStringAsFixed(1)}×'),
        Slider(
            value: s.sensitivity,
            min: .5,
            max: 2,
            divisions: 15,
            onChanged: (v) => setState(() => s.sensitivity = v),
            onChangeEnd: (_) => s.save()),
        option('Invert vertical', s.invert, (v) => s.invert = v),
        option('Left-handed fire', s.mirror, (v) => s.mirror = v),
        option('Sound', s.sound, (v) => s.sound = v),
        option('Vibrate on kill', s.haptic, (v) => s.haptic = v),
        option('Low graphics (Lite mode)', s.low, (v) => s.low = v),
        option('Registered cover barriers', s.coverEnabled,
            (v) => s.coverEnabled = v),
        option('Clap shield • solo microphone', s.clap, (v) => s.clap = v),
        option('Use grid instead of camera', s.arena, (v) => s.arena = v),
      ])));
}
