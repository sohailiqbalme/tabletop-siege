import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'game/siege_game.dart';
import 'screens/game_over_screen.dart';
import 'screens/game_screen.dart';
import 'screens/start_screen.dart';
import 'services/settings.dart';
import 'theme/siege_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(
    const <DeviceOrientation>[DeviceOrientation.portraitUp],
  );
  await Settings.current.load();
  await Settings.current.applyFullscreen();
  runApp(const TabletopSiegeApp());
}

/// Root widget configuring portrait AR-Lite theme and smooth routes.
class TabletopSiegeApp extends StatelessWidget {
  const TabletopSiegeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tabletop Siege',
      debugShowCheckedModeBanner: false,
      theme: buildSiegeTheme(),
      initialRoute: '/',
      onGenerateRoute: (RouteSettings settings) {
        switch (settings.name) {
          case '/game':
            return siegeRoute<void>(const GameScreen(), settings: settings);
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
            return siegeRoute<void>(
              GameOverScreen(result: result),
              settings: settings,
            );
          case '/':
          default:
            return siegeRoute<void>(const StartScreen(), settings: settings);
        }
      },
    );
  }
}
