import 'package:material_ui/material_ui.dart';
import '../game/blaster.dart';
import '../services/device_capability.dart';
import '../services/settings.dart';
import 'diagnostics_screen.dart';
import 'game_screen.dart';
import 'marker_ar_screen.dart';
import 'room_screen.dart';
import 'settings_screen.dart';

class StartScreen extends StatefulWidget {
  const StartScreen(
      {super.key, this.onPlay, this.controlModeLabel = 'GYRO OR TOUCH'});
  final VoidCallback? onPlay;
  final String controlModeLabel;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  QualityProfile? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final caps = await DeviceCapabilityManager.instance.probe();
    if (!mounted) return;
    setState(() => _profile = caps.recommendedProfile);
  }

  @override
  Widget build(BuildContext context) {
    void openRoom(bool create, {bool duel = false}) => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => RoomScreen(create: create, duel: duel),
          ),
        );

    final prefs = Settings.current;

    return Scaffold(
      body: CustomPaint(
        painter: const _TacticalGridPainter(),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          widget.controlModeLabel,
                          style: const TextStyle(
                            letterSpacing: 1.6,
                            fontSize: 12,
                            color: Color(0xff34ffa0),
                          ),
                        ),
                        if (_profile != null)
                          GestureDetector(
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                  builder: (_) => const DiagnosticsScreen()),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF142238),
                                borderRadius: BorderRadius.circular(10),
                                border:
                                    Border.all(color: const Color(0xFF38BDF8)),
                              ),
                              child: Text(
                                '${_profile!.label} MODE',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF7DD3FC),
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Image.asset('assets/images/logo.png', height: 118),
                    const SizedBox(height: 2),
                    const Text(
                      'TABLETOP SIEGE',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2.2,
                        color: Color(0xffffd166),
                        shadows: [
                          Shadow(color: Color(0xaaFF5252), blurRadius: 14),
                        ],
                      ),
                    ),
                    const Text(
                      'DEFEND THE TABLE • SURVIVE THE WAVES',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2.4,
                        color: Color(0xff34ffa0),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 132,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0x000b1220),
                                    Color(0xaa234659),
                                  ],
                                ),
                                border: Border.all(
                                  color: const Color(0x334beaff),
                                  width: 2.5,
                                ),
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                          ),
                          Align(
                            alignment: const Alignment(-.68, 0.85),
                            child: Image.asset('assets/images/tank.png',
                                height: 122),
                          ),
                          Align(
                            alignment: const Alignment(.63, -.75),
                            child: Image.asset('assets/images/drone.png',
                                height: 92),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      children: [
                        for (final b in BlasterType.values)
                          ChoiceChip(
                            label: Text(
                              b.label,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: prefs.blaster == b,
                            onSelected: (_) {
                              setState(() => prefs.blaster = b);
                              prefs.save();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xffff5252),
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 56),
                      ),
                      onPressed: widget.onPlay ??
                          () => Navigator.pushNamed(context, '/game'),
                      child: const Text(
                        'PLAY',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'OFFLINE LAN MULTIPLAYER  •  2–4 PLAYERS',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        letterSpacing: 1.2,
                        color: Color(0xffadd3ef),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => openRoom(true, duel: true),
                          icon: const Icon(Icons.flash_on, size: 18),
                          label: const Text('Room Duel 2-4'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => openRoom(true),
                          icon: const Icon(Icons.wifi_tethering, size: 18),
                          label: const Text('Create room'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => openRoom(false),
                          icon: const Icon(Icons.radar, size: 18),
                          label: const Text('Join room'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const GameScreen(practice: true),
                            ),
                          ),
                          icon: const Icon(Icons.timer, size: 18),
                          label: const Text('Training'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const MarkerArScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_scanner, size: 18),
                          label: const Text('Marker AR'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        TextButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const DiagnosticsScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.memory, size: 16),
                          label: const Text('Diagnostics'),
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => const SettingsScreen(),
                            ),
                          ),
                          icon: const Icon(Icons.tune, size: 16),
                          label: const Text('Settings'),
                        ),
                      ],
                    ),
                    const Text(
                      'Play in a clear, safe area • Do not run while looking through the camera.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 10,
                        color: Color(0xFF64748B),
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

class _TacticalGridPainter extends CustomPainter {
  const _TacticalGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint linePaint = Paint()
      ..color = const Color(0x1834FFA0)
      ..strokeWidth = 1.0;

    const double step = 36.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
