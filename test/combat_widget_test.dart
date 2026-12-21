import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Simulation;
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/simulation.dart';
import 'package:tabletop_siege/game/siege_game.dart';
import 'package:tabletop_siege/screens/game_screen.dart';
import 'package:tabletop_siege/screens/start_screen.dart';
import 'package:tabletop_siege/screens/game_over_screen.dart';
import 'package:tabletop_siege/services/settings.dart';
import 'package:tabletop_siege/services/aim_service.dart';

class Encounter implements MatchPort {
  @override
  final Simulation view = Simulation(seed: 1, squad: true);
  @override
  bool paused = false;
  @override
  String connection = 'LAN';
  @override
  void Function(String, double, double)? feedback;
  @override
  void interpolate() {}
  @override
  void fire(double yaw, double pitch) =>
      view.resolve(0, choose(view.enemies, yaw, pitch));
  @override
  void mark(int id) => view.mark(0, id);
  @override
  void shield() => view.shield();
}

void main() {
  testWidgets(
      'narrow bright/dark HUD, mirrored touch drag during Fire, pointer cancellation',
      (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final prefs = Settings.current
      ..mode = AimMode.drag
      ..mirror = true
      ..arena = true
      ..clap = true;
    addTearDown(() {
      prefs.mode = AimMode.auto;
      prefs.mirror = prefs.arena = prefs.clap = false;
    });
    final aim = AimService();
    addTearDown(aim.dispose);
    final match = Encounter();
    final tank = match.view.enemies.first
      ..reset(type: EnemyType.tank, id: 1, angle: 0, travelDuration: 999);
    await tester
        .pumpWidget(MaterialApp(home: GameScreen(match: match, aim: aim)));
    await tester.pump();
    final center = tester.getCenter(find.text('FIRE'));
    expect(center.dx, lessThan(160));
    final fire = await tester.startGesture(center, pointer: 1);
    expect(tank.hp, 2);
    final drag = await tester.startGesture(const Offset(180, 300), pointer: 2);
    await drag.moveBy(const Offset(-32, 10));
    expect(aim.myAngle, 6);
    expect(aim.pitch, greaterThan(0));
    await fire.cancel();
    await drag.up();
    expect(
        tester.widget<GameHudOverlay>(find.byType(GameHudOverlay)).held!.value,
        isFalse);
    await tester.pumpWidget(const SizedBox());
    for (final color in [Colors.white, Colors.black]) {
      for (final screen in <Widget>[
        const StartScreen(),
        const GameOverScreen(
            result: GameResult(
                victory: true,
                score: 123,
                waveReached: 3,
                enemiesDefeated: 24)),
        GameHudOverlay(
            hudStateListenable: ValueNotifier(GameHudState.initial),
            aimModeListenable: aim.modeNotifier,
            onToggleAimMode: () {},
            onRecenter: () {},
            onFire: () {},
            onShield: () {},
            onMark: () {})
      ]) {
        await tester.pumpWidget(MaterialApp(
            home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
                child: Scaffold(backgroundColor: color, body: screen))));
        expect(tester.takeException(), isNull);
      }
    }
  });
}
