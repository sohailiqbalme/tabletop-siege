import 'package:material_ui/material_ui.dart';
import '../services/settings.dart';
import '../services/aim_service.dart';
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
        Wrap(spacing: 8, children: [
          for (final mode in AimMode.values)
            ChoiceChip(
                label: Text(mode.label),
                selected: mode == s.mode,
                onSelected: (_) => change(() => s.mode = mode))
        ]),
        const Text(
            'Gyro tracks turns. In Touch, hold still and swipe the scene. A turn alone won’t keep a target fixed to your table.'),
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
            label: const Text('20-second practice')),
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
        option('Low graphics', s.low, (v) => s.low = v),
        option('Clap shield • solo microphone', s.clap, (v) => s.clap = v),
        option('Use grid instead of camera', s.arena, (v) => s.arena = v),
      ])));
}
