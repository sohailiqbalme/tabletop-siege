import 'package:material_ui/material_ui.dart';
import 'settings_screen.dart';
import 'room_screen.dart';

class StartScreen extends StatelessWidget {
  const StartScreen(
      {super.key, this.onPlay, this.controlModeLabel = 'GYRO OR TOUCH'});
  final VoidCallback? onPlay;
  final String controlModeLabel;
  @override
  Widget build(BuildContext context) {
    void room(bool create) => Navigator.push(context,
        MaterialPageRoute<void>(builder: (_) => RoomScreen(create: create)));
    return Scaffold(
        body: CustomPaint(
            painter: const _TacticalGridPainter(),
            child: SafeArea(
                child: Center(
                    child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 16),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 400),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const Text('TABLETOP SIEGE',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          fontSize: 30,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: 1.7)),
                                  Text(controlModeLabel,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          letterSpacing: 2,
                                          color: Color(0xff34ffa0))),
                                  SizedBox(
                                      height: 160,
                                      child: Stack(children: [
                                        Positioned.fill(
                                            child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                    gradient:
                                                        const LinearGradient(
                                                            begin: Alignment
                                                                .topCenter,
                                                            end: Alignment
                                                                .bottomCenter,
                                                            colors: [
                                                          Color(0x000b1220),
                                                          Color(0xaa234659)
                                                        ]),
                                                    border:
                                                        Border.all(
                                                            color: const Color(
                                                                0x334beaff),
                                                            width: 3),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            18)))),
                                        Align(
                                            alignment: const Alignment(-.68, 1),
                                            child: Image.asset(
                                                'assets/images/tank.png',
                                                height: 130)),
                                        Align(
                                            alignment:
                                                const Alignment(.63, -.8),
                                            child: Image.asset(
                                                'assets/images/drone.png',
                                                height: 94)),
                                      ])),
                                  const SizedBox(height: 14),
                                  const Text(
                                      'Quick solo • Defend your base through 3 waves',
                                      textAlign: TextAlign.center),
                                  const SizedBox(height: 8),
                                  FilledButton(
                                      style: FilledButton.styleFrom(
                                          backgroundColor:
                                              const Color(0xff34ffa0),
                                          foregroundColor:
                                              const Color(0xff07131a),
                                          minimumSize: const Size(48, 58)),
                                      onPressed: onPlay ??
                                          () => Navigator.pushNamed(
                                              context, '/game'),
                                      child: const Text('PLAY',
                                          style: TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 2))),
                                  const SizedBox(height: 14),
                                  const Text('SQUAD DEFENSE   /   LOCAL WI-FI',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                          letterSpacing: 1.4,
                                          color: Color(0xffadd3ef))),
                                  OutlinedButton.icon(
                                      onPressed: () => room(true),
                                      icon: const Icon(Icons.wifi_tethering),
                                      label: const Text('Create room')),
                                  OutlinedButton.icon(
                                      onPressed: () => room(false),
                                      icon: const Icon(Icons.radar),
                                      label: const Text('Join room')),
                                  TextButton.icon(
                                      onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                              builder: (_) =>
                                                  const SettingsScreen())),
                                      icon: const Icon(Icons.tune),
                                      label: const Text('Settings & practice'))
                                ])))))));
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
