import 'package:camera/camera.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../game/siege_game.dart';
import '../services/aim_service.dart';
import '../services/camera_service.dart';
import '../services/clap_service.dart';

/// Main gameplay screen composed of a 3-layer Stack:
/// [1] Rear CameraPreview (or tactical grid fallback)
/// [2] Transparent Flame GameWidget
/// [3] Lightweight HUD and thumb controls
class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final CameraService _cameraService;
  late final AimService _aimService;
  late final ClapService _clapService;
  late final SiegeGame _game;

  bool _navigatedOut = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _cameraService = CameraService();
    _aimService = AimService();
    _clapService = ClapService();
    _game = SiegeGame(
      aimService: _aimService,
      onGameOver: _handleGameOver,
      onShieldConsumed: _clapService.markUsed,
    );

    _aimService.start();
    _cameraService.initialize();
    _clapService.start(onClap: _onNoiseShieldTrigger);
  }

  void _onNoiseShieldTrigger() {
    if (!mounted || _navigatedOut) return;
    _game.activateShield();
  }

  void _handleGameOver(GameResult result) {
    if (!mounted || _navigatedOut) return;
    _navigatedOut = true;
    _clapService.pause();
    _aimService.pause();
    _cameraService.pause();

    Navigator.of(context).pushReplacementNamed(
      '/game_over',
      arguments: result,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_navigatedOut) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _game.pauseGameplay();
      _aimService.pause();
      _clapService.pause();
      _cameraService.pause();
    } else if (state == AppLifecycleState.resumed) {
      _cameraService.resume();
      _aimService.resume();
      _clapService.resume();
      _game.resumeGameplay();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clapService.dispose();
    _aimService.dispose();
    _cameraService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A111D),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Layer 1: Camera feed or clean dark tactical grid fallback.
          _CameraBackgroundLayer(cameraService: _cameraService),

          // Layer 2: Transparent Flame engine with drag-to-aim input.
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragUpdate: (DragUpdateDetails details) {
              _game.handleHorizontalDrag(details.delta.dx);
            },
            child: GameWidget<SiegeGame>(game: _game),
          ),

          // Layer 3: Lightweight tactical HUD & controls.
          GameHudOverlay(
            hudStateListenable: _game.hudStateNotifier,
            aimModeListenable: _aimService.modeNotifier,
            onToggleAimMode: _aimService.toggleMode,
            onFire: _game.fire,
            onRecenter: _game.recenter,
            onShield: _game.activateShield,
          ),
        ],
      ),
    );
  }
}

class _CameraBackgroundLayer extends StatelessWidget {
  const _CameraBackgroundLayer({required this.cameraService});

  final CameraService cameraService;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<CameraStatus>(
      valueListenable: cameraService.statusNotifier,
      builder: (BuildContext context, CameraStatus status, Widget? child) {
        final CameraController? controller = cameraService.controller;
        if (status == CameraStatus.ready &&
            controller != null &&
            controller.value.isInitialized) {
          final Size? previewSize = controller.value.previewSize;
          final double width = previewSize?.height ?? 720;
          final double height = previewSize?.width ?? 1280;
          return ClipRect(
            child: SizedBox.expand(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: width,
                  height: height,
                  child: CameraPreview(controller),
                ),
              ),
            ),
          );
        }

        return const _FallbackArenaBackground();
      },
    );
  }
}

class _FallbackArenaBackground extends StatelessWidget {
  const _FallbackArenaBackground();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFF0A1220),
      child: CustomPaint(
        painter: _ArenaGridPainter(),
      ),
    );
  }
}

class _ArenaGridPainter extends CustomPainter {
  const _ArenaGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gridPaint = Paint()
      ..color = const Color(0x2234FFA0)
      ..strokeWidth = 1.0;

    final double horizonY = size.height * 0.48;
    canvas.drawLine(Offset(0, horizonY), Offset(size.width, horizonY), gridPaint);

    const double step = 40.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Decoupled HUD widget for smooth rendering and easy widget testing.
class GameHudOverlay extends StatelessWidget {
  const GameHudOverlay({
    super.key,
    required this.hudStateListenable,
    required this.aimModeListenable,
    required this.onToggleAimMode,
    required this.onFire,
    required this.onRecenter,
    required this.onShield,
  });

  final ValueNotifier<GameHudState> hudStateListenable;
  final ValueNotifier<AimMode> aimModeListenable;
  final VoidCallback onToggleAimMode;
  final VoidCallback onFire;
  final VoidCallback onRecenter;
  final VoidCallback onShield;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: ValueListenableBuilder<GameHudState>(
          valueListenable: hudStateListenable,
          builder: (BuildContext context, GameHudState hud, Widget? child) {
            final double healthRatio =
                (hud.baseHealth / SiegeGame.initialBaseHealth).clamp(0.0, 1.0);
            final Color healthColor = healthRatio > 0.5
                ? const Color(0xFF4ADE80)
                : (healthRatio > 0.25
                    ? const Color(0xFFFACC15)
                    : const Color(0xFFEF4444));

            return Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Column(
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        // Wave badge
                        _HudPill(
                          child: Text(
                            'WAVE ${hud.wave}/${hud.totalWaves}',
                            style: const TextStyle(
                              color: Color(0xFF34FFA0),
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Score pill
                        _HudPill(
                          child: Text(
                            'SCORE ${hud.score}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const Spacer(),
                        // Aim mode badge (tappable toggle for GYRO / DRAG)
                        ValueListenableBuilder<AimMode>(
                          valueListenable: aimModeListenable,
                          builder: (
                            BuildContext context,
                            AimMode mode,
                            Widget? child,
                          ) {
                            final String label =
                                mode == AimMode.gyro ? 'GYRO' : 'DRAG';
                            return GestureDetector(
                              onTap: onToggleAimMode,
                              child: _HudPill(
                                borderColor: mode == AimMode.gyro
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFFFACC15),
                                child: Text(
                                  label,
                                  style: TextStyle(
                                    color: mode == AimMode.gyro
                                        ? const Color(0xFF7DD3FC)
                                        : const Color(0xFFFDE047),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Base health bar
                    Row(
                      children: <Widget>[
                        const Text(
                          'HP',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: healthRatio,
                              minHeight: 12,
                              backgroundColor: const Color(0xB3111827),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(healthColor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${hud.baseHealth}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    if (hud.shieldActive) ...<Widget>[
                      const SizedBox(height: 8),
                      _HudPill(
                        borderColor: const Color(0xFF38BDF8),
                        child: Text(
                          'SHIELD ACTIVE • ${hud.shieldSecondsLeft}s',
                          style: const TextStyle(
                            color: Color(0xFF7DD3FC),
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),

                // Bottom action controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    _SecondaryActionButton(
                      label: 'RECENTER',
                      icon: Icons.my_location,
                      enabled: true,
                      onPressed: onRecenter,
                    ),
                    SizedBox(
                      width: 108,
                      height: 108,
                      child: ElevatedButton(
                        onPressed: onFire,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFF4D2E),
                          foregroundColor: Colors.white,
                          shape: const CircleBorder(
                            side: BorderSide(color: Colors.white, width: 3),
                          ),
                          padding: EdgeInsets.zero,
                          elevation: 0,
                        ),
                        child: const Text(
                          'FIRE',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                    ),
                    _SecondaryActionButton(
                      label: hud.shieldActive
                          ? 'ON'
                          : (hud.shieldUsed ? 'USED' : 'SHIELD'),
                      icon: Icons.shield,
                      enabled: !hud.shieldUsed,
                      onPressed: hud.shieldUsed ? null : onShield,
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HudPill extends StatelessWidget {
  const _HudPill({
    required this.child,
    this.borderColor = const Color(0x66FFFFFF),
  });

  final Widget child;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xB80B1220),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: child,
    );
  }
}

class _SecondaryActionButton extends StatelessWidget {
  const _SecondaryActionButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 96,
      height: 64,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: enabled
              ? const Color(0xD6162238)
              : const Color(0x80162238),
          foregroundColor: enabled ? Colors.white : const Color(0xFF64748B),
          disabledBackgroundColor: const Color(0x80162238),
          disabledForegroundColor: const Color(0xFF64748B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
              color: enabled
                  ? const Color(0xFF34FFA0)
                  : const Color(0xFF334155),
              width: 1.4,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          elevation: 0,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 20),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
