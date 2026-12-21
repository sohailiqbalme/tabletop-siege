import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'services/settings.dart';
import 'game/siege_game.dart';
import 'screens/game_over_screen.dart';
import 'screens/game_screen.dart';
import 'screens/start_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
    const <DeviceOrientation>[DeviceOrientation.portraitUp],
  );
  await Settings.current.load();
  runApp(const TabletopSiegeApp());
}

/// Root widget configuring portrait AR-Lite theme and routes.
class TabletopSiegeApp extends StatelessWidget {
  const TabletopSiegeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tabletop Siege',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1220),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF34FFA0),
          brightness: Brightness.dark,
        ),
      ),
      initialRoute: '/',
      onGenerateRoute: (RouteSettings settings) {
        switch (settings.name) {
          case '/game':
            return MaterialPageRoute<void>(
              builder: (_) => const GameScreen(),
              settings: settings,
            );
          case '/game_over':
            final Object? args = settings.arguments;
            final GameResult result = args is GameResult
                ? args
                : const GameResult(
                    victory: false,
                    score: 0,
                    waveReached: 1,
                    enemiesDefeated: 0,
                  );
            return MaterialPageRoute<void>(
              builder: (_) => GameOverScreen(result: result),
              settings: settings,
            );
          case '/':
          default:
            return MaterialPageRoute<void>(
              builder: (_) => const StartScreen(),
              settings: settings,
            );
        }
      },
    );
  }
}
