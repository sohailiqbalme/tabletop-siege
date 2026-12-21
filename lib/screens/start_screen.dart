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
                    Image.asset('assets/images/logo.png', height: 56),
                    const SizedBox(height: 2),
                    const Text(
                      'TABLETOP SIEGE',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 30,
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
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image.asset('assets/images/tank.png', height: 34),
                        const SizedBox(width: 18),
                        Image.asset('assets/images/drone.png', height: 30),
                      ],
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
                    _modeCard(
                      index: 0,
                      title: 'ROOM DUEL 2-4',
                      subtitle:
                          'Tagless room fight • 4 = 2v2 • first to 3 • Join uses host code',
                      color: const Color(0xffff5252),
                      icon: Icons.flash_on,
                      children: [
                        Row(children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xffff5252),
                                foregroundColor: Colors.white,
                                minimumSize: const Size(48, 52),
                              ),
                              onPressed: () => openRoom(true, duel: true),
                              icon: const Icon(Icons.flash_on, size: 18),
                              label: const Text('Room Duel 2-4',
                                  style:
                                      TextStyle(fontWeight: FontWeight.w900)),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(48, 52)),
                              onPressed: () => openRoom(false),
                              icon: const Icon(Icons.radar, size: 18),
                              label: const Text('Join room'),
                            ),
                          ),
                        ]),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _modeCard(
                      index: 1,
                      title: 'TABLETOP DEFENSE',
                      subtitle: 'Solo waves or squad defense • OFFLINE LAN 2–4 PLAYERS',
                      color: const Color(0xff34ffa0),
                      icon: Icons.shield,
                      children: [
                        Row(children: [
                          Expanded(
                            child: FilledButton(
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
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(48, 56)),
                              onPressed: () => openRoom(true),
                              icon: const Icon(Icons.wifi_tethering, size: 18),
                              label: const Text('Create room'),
                            ),
                          ),
                        ]),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _modeCard(
                      index: 2,
                      title: 'MARKER AR + TRAINING',
                      subtitle: 'Printed-tag arena and a 20-second aim drill',
                      color: const Color(0xFF38BDF8),
                      icon: Icons.qr_code_scanner,
                      children: [
                        Row(children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) => const MarkerArScreen(),
                                ),
                              ),
                              icon: const Icon(Icons.qr_code_scanner, size: 18),
                              label: const Text('Marker AR'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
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
                          ),
                        ]),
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

  /// One home mode card with a cheap staggered fade/rise entrance.
  Widget _modeCard({
    required int index,
    required String title,
    required String subtitle,
    required Color color,
    required IconData icon,
    required List<Widget> children,
  }) =>
      TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Duration(milliseconds: 420 + index * 130),
        curve: Curves.easeOutCubic,
        builder: (_, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
              offset: Offset(0, 16 * (1 - t)), child: child),
        ),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            color: const Color(0xCC0B1220),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: 0.65), width: 1.6),
            boxShadow: [
              BoxShadow(color: color.withValues(alpha: 0.18), blurRadius: 16)
            ],
          ),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Icon(icon, color: color, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(title,
                        style: TextStyle(
                            color: color,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.1)),
                  ),
                ]),
                const SizedBox(height: 3),
                Text(subtitle,
                    style: const TextStyle(
                        fontSize: 11.5, color: Color(0xFFCBD5E1))),
                const SizedBox(height: 10),
                ...children,
              ]),
        ),
      );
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
