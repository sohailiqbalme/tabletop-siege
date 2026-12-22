import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabletop_siege/game/blaster.dart';
import 'package:tabletop_siege/game/loadout_data.dart';
import 'package:tabletop_siege/screens/loading_screen.dart';
import 'package:tabletop_siege/screens/loadout_screen.dart';
import 'package:tabletop_siege/screens/profile_screen.dart';
import 'package:tabletop_siege/screens/settings_screen.dart';
import 'package:tabletop_siege/screens/start_screen.dart';
import 'package:tabletop_siege/services/settings.dart';
import 'package:tabletop_siege/services/sound_engine.dart';
import 'package:tabletop_siege/theme/siege_theme.dart';

void main() {
  setUp(() {
    Settings.current.resetToDefaults();
    Settings.current.resetStats();
  });

  group('Commercial UI/UX & Loadout/Profile features', () {
    test('Settings records career stats, rank progression, and custom skin color', () {
      final s = Settings.current;
      expect(s.rankTitle, 'RECRUIT');
      s.recordMatch(won: true, kills: 12, score: 340);
      s.recordMatch(won: false, kills: 15, score: 180);
      expect(s.matchesPlayed, 2);
      expect(s.matchesWon, 1);
      expect(s.winRate, closeTo(0.5, 0.001));
      expect(s.totalKills, 27);
      expect(s.bestScore, 340);
      expect(s.rankTitle, 'SPECIALIST');

      s.skinIndex = 2; // Apex Gold
      expect(s.activeWeaponColorArgb, WeaponSkin.byIndex(2).color.toARGB32());
      s.resetStats();
      expect(s.matchesPlayed, 0);
      expect(s.bestScore, 0);
    });

    testWidgets('StartScreen shows full commercial menu and opens multiplayer sheet',
        (tester) async {
      final sfx = SoundEngine(headless: true);
      addTearDown(sfx.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSiegeTheme(),
          home: StartScreen(soundEngine: sfx),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      expect(find.text('TABLETOP SIEGE'), findsOneWidget);
      expect(find.text('PLAY'), findsOneWidget);
      expect(find.text('MULTIPLAYER'), findsOneWidget);
      expect(find.text('LOADOUT'), findsOneWidget);
      expect(find.text('PROFILE'), findsOneWidget);
      expect(find.text('SETTINGS'), findsOneWidget);
      expect(find.text('EXIT'), findsOneWidget);

      await tester.tap(find.text('MULTIPLAYER'));
      await tester.pumpAndSettle();
      expect(find.text('SELECT GAME MODE'), findsOneWidget);
      expect(find.text('ROOM DUEL 2–4'), findsOneWidget);
      expect(find.text('SQUAD DEFENSE'), findsOneWidget);
      expect(find.text('MARKER AR ARENA'), findsOneWidget);
    });

    testWidgets('LoadoutScreen switches weapons, plays audio, equips, and picks operator',
        (tester) async {
      final events = <String>[];
      final sfx = SoundEngine(
        headless: true,
        onEvent: (asset, _) => events.add(asset),
      );
      addTearDown(sfx.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildSiegeTheme(),
          home: LoadoutScreen(soundEngine: sfx),
        ),
      );
      final sniperFinder = find.text('SNIPER');
      await tester.ensureVisible(sniperFinder);
      await tester.pumpAndSettle();
      await tester.tap(sniperFinder);
      await tester.pump();
      final testFire = find.text('TEST FIRE');
      await tester.ensureVisible(testFire);
      await tester.pumpAndSettle();
      await tester.tap(testFire);
      await tester.pump();
      expect(events, contains(BlasterType.sniper.fireSound));

      final equipBtn = find.text('EQUIP SNIPER');
      await tester.ensureVisible(equipBtn);
      await tester.pumpAndSettle();
      await tester.tap(equipBtn);
      await tester.pump();
      expect(Settings.current.blaster, BlasterType.sniper);

      await tester.tap(find.text('OPERATORS'));
      await tester.pumpAndSettle();
      final valk = find.text('VALKYRIE');
      await tester.ensureVisible(valk);
      await tester.pumpAndSettle();
      await tester.tap(valk);
      await tester.pump();
      expect(Settings.current.operatorIndex, 3);
    });

    testWidgets('ProfileScreen updates call sign and displays stats',
        (tester) async {
      Settings.current.recordMatch(won: true, kills: 10, score: 250);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSiegeTheme(),
          home: const ProfileScreen(),
        ),
      );
      expect(find.text('CAREER STATS'), findsOneWidget);
      expect(find.text('250'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Viper');
      await tester.tap(find.text('SAVE'));
      await tester.pump();
      expect(Settings.current.callSign, 'VIPER');
    });

    testWidgets('SettingsScreen switches tabs and toggles fullscreen/resolution',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSiegeTheme(),
          home: const SettingsScreen(),
        ),
      );
      expect(find.text('CONTROLS'), findsOneWidget);
      await tester.tap(find.text('GRAPHICS'));
      await tester.pump();
      expect(find.text('DISPLAY & QUALITY'), findsOneWidget);
      await tester.tap(find.text('720p'));
      await tester.pump();
      expect(Settings.current.cameraResHeight, 720);

      await tester.tap(find.text('AUDIO'));
      await tester.pump();
      expect(find.text('AUDIO MIXER'), findsOneWidget);
    });

    testWidgets('MatchLoadingScreen transitions cleanly to destination',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSiegeTheme(),
          home: const MatchLoadingScreen(
            modeTitle: 'TEST MATCH',
            duration: Duration(milliseconds: 200),
            destination: Scaffold(body: Center(child: Text('LOADED'))),
          ),
        ),
      );
      expect(find.text('TEST MATCH'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      expect(find.text('LOADED'), findsOneWidget);
    });
  });
}
