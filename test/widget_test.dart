import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/siege_game.dart';
import 'package:tabletop_siege/screens/game_over_screen.dart';
import 'package:tabletop_siege/screens/game_screen.dart';
import 'package:tabletop_siege/screens/start_screen.dart';
import 'package:tabletop_siege/services/aim_service.dart';

void main() {
  testWidgets('StartScreen shows title, controls hint, and fires Play',
      (WidgetTester tester) async {
    bool playPressed = false;

    await tester.pumpWidget(
      MaterialApp(
        home: StartScreen(
          onPlay: () {
            playPressed = true;
          },
        ),
      ),
    );

    expect(find.text('TABLETOP SIEGE'), findsOneWidget);
    expect(find.text('PLAY'), findsOneWidget);
    expect(find.textContaining('GYRO'), findsOneWidget);

    await tester.tap(find.text('PLAY'));
    await tester.pump();
    expect(playPressed, isTrue);
  });

  testWidgets('GameOverScreen renders Victory state and triggers callbacks',
      (WidgetTester tester) async {
    bool restarted = false;
    bool wentHome = false;

    await tester.pumpWidget(
      MaterialApp(
        home: GameOverScreen(
          result: const GameResult(
            victory: true,
            score: 240,
            waveReached: 3,
            enemiesDefeated: 12,
          ),
          onRestart: () {
            restarted = true;
          },
          onHome: () {
            wentHome = true;
          },
        ),
      ),
    );

    expect(find.text('VICTORY!'), findsOneWidget);
    expect(find.text('240'), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);

    await tester.tap(find.text('RESTART'));
    await tester.tap(find.text('HOME'));
    expect(restarted, isTrue);
    expect(wentHome, isTrue);
  });

  testWidgets('GameOverScreen renders Defeat state',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: GameOverScreen(
          result: GameResult(
            victory: false,
            score: 50,
            waveReached: 2,
            enemiesDefeated: 3,
          ),
        ),
      ),
    );

    expect(find.text('BASE DESTROYED'), findsOneWidget);
    expect(find.text('50'), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
  });

  testWidgets('GameHudOverlay reflects score, HP, wave, mode, and shield',
      (WidgetTester tester) async {
    final ValueNotifier<GameHudState> hudState =
        ValueNotifier<GameHudState>(GameHudState.initial);
    final ValueNotifier<AimMode> aimMode = ValueNotifier<AimMode>(AimMode.gyro);
    addTearDown(hudState.dispose);
    addTearDown(aimMode.dispose);

    int fireCount = 0;
    int recenterCount = 0;
    int shieldCount = 0;
    int toggleCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GameHudOverlay(
            hudStateListenable: hudState,
            aimModeListenable: aimMode,
            onToggleAimMode: () {
              toggleCount++;
              aimMode.value = AimMode.drag;
            },
            onFire: () => fireCount++,
            onRecenter: () => recenterCount++,
            onShield: () => shieldCount++,
          ),
        ),
      ),
    );

    expect(find.text('WAVE 1/3'), findsOneWidget);
    expect(find.text('SCORE 0'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('GYRO'), findsOneWidget);
    expect(find.text('SHIELD'), findsOneWidget);

    await tester.tap(find.text('FIRE'));
    await tester.tap(find.text('RECENTER'));
    await tester.tap(find.text('SHIELD'));
    await tester.tap(find.text('GYRO'));
    await tester.pump();

    expect(fireCount, 1);
    expect(recenterCount, 1);
    expect(shieldCount, 1);
    expect(toggleCount, 1);
    expect(find.text('DRAG'), findsOneWidget);

    hudState.value = const GameHudState(
      score: 90,
      baseHealth: 75,
      wave: 2,
      totalWaves: 3,
      shieldUsed: true,
      shieldActive: true,
      shieldSecondsLeft: 3,
    );
    await tester.pump();

    expect(find.text('WAVE 2/3'), findsOneWidget);
    expect(find.text('SCORE 90'), findsOneWidget);
    expect(find.text('75'), findsOneWidget);
    expect(find.text('SHIELD ACTIVE • 3s'), findsOneWidget);
    expect(find.text('ON'), findsOneWidget);
  });
}
