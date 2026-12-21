import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tabletop_siege/game/arena_calibration.dart';
import 'package:tabletop_siege/game/blaster.dart';
import 'package:tabletop_siege/game/cover.dart';
import 'package:tabletop_siege/game/game_mode.dart';
import 'package:tabletop_siege/game/model_geometry.dart';
import 'package:tabletop_siege/screens/arena_calibration_screen.dart';
import 'package:tabletop_siege/screens/registration_screen.dart';
import 'package:tabletop_siege/services/native_vision_service.dart';
import 'package:tabletop_siege/services/registration.dart';
import 'package:tabletop_siege/services/settings.dart';

void main() {
  group('Coordinate transform & dedup / stale rejection', () {
    test('transformNormalizedPoint maps 0/90/180/270 correctly', () {
      expect(transformNormalizedPoint(0.2, 0.3, 0), (0.2, 0.3));
      expect(transformNormalizedPoint(0.2, 0.3, 90), (0.7, 0.2));
      expect(transformNormalizedPoint(0.2, 0.3, 180), (0.8, 0.7));
      expect(transformNormalizedPoint(0.2, 0.3, 270), (0.3, 0.8));
    });

    test('deduplicates same tag ID keeping highest margin and rejects older ts',
        () {
      final service = NativeVisionService();
      addTearDown(service.dispose);

      service.ingestFrame(const VisionFrame(
        frameWidth: 640,
        frameHeight: 480,
        rotationDeg: 0,
        analysisMs: 10,
        fps: 12,
        nativeAvailable: true,
        timestampMs: 500,
        markers: [
          DetectedMarker(
            id: 0,
            registered: true,
            margin: 20,
            cx: 0.5,
            cy: 0.5,
            corners: [],
            yawDeg: 2,
            pitchDeg: 0,
            distMeters: 2.0,
          ),
          DetectedMarker(
            id: 0,
            registered: true,
            margin: 54,
            cx: 0.55,
            cy: 0.5,
            corners: [],
            yawDeg: 6,
            pitchDeg: 0,
            distMeters: 1.8,
          ),
        ],
      ));

      final t = service.markerTracker.activeTarget(0);
      expect(t, isNotNull);
      expect(t!.yawDegrees, 6.0);

      // Out-of-order stale timestamp must be ignored.
      service.ingestFrame(const VisionFrame(
        frameWidth: 640,
        frameHeight: 480,
        rotationDeg: 0,
        analysisMs: 10,
        fps: 12,
        nativeAvailable: true,
        timestampMs: 300,
        markers: [
          DetectedMarker(
            id: 0,
            registered: true,
            margin: 60,
            cx: 0.1,
            cy: 0.1,
            corners: [],
            yawDeg: -20,
            pitchDeg: 0,
            distMeters: 5.0,
          ),
        ],
      ));
      expect(service.markerTracker.activeTarget(0)!.yawDegrees, 6.0);
    });
  });

  group('RegistrationRegistry identity & expiry', () {
    test('enforces unique session ID, unique marker ID, disconnect & reassign',
        () {
      final reg = RegistrationRegistry();
      expect(
        reg.register(
          sessionId: 'sess1',
          playerId: 0,
          displayName: 'Alpha',
          markerId: 0,
          team: SquadTeam.alpha,
          nowMs: 1000,
        ),
        isNull,
      );
      // Duplicate session ID rejected.
      expect(
        reg.register(
          sessionId: 'sess1',
          playerId: 1,
          displayName: 'Bravo',
          markerId: 1,
          team: SquadTeam.bravo,
          nowMs: 1000,
        ),
        isNotNull,
      );
      // Duplicate marker ID rejected.
      expect(
        reg.register(
          sessionId: 'sess2',
          playerId: 1,
          displayName: 'Bravo',
          markerId: 0,
          team: SquadTeam.bravo,
          nowMs: 1000,
        ),
        isNotNull,
      );
      // Valid second player.
      expect(
        reg.register(
          sessionId: 'sess2',
          playerId: 1,
          displayName: 'Bravo',
          markerId: 1,
          team: SquadTeam.bravo,
          nowMs: 1000,
        ),
        isNull,
      );
      expect(reg.resolveMarker(1, 2000)?.displayName, 'Bravo');
      // Disconnected player marker suspended.
      reg.setConnected(1, false);
      expect(reg.resolveMarker(1, 2000), isNull);
      reg.setConnected(1, true);
      // Expired session rejected.
      expect(
        reg.resolveMarker(1, 1000 + RegistrationRegistry.maxSessionAgeMs + 1),
        isNull,
      );
      // Reassign marker cleanly.
      expect(reg.reassignMarker(1, 3), isNull);
      expect(reg.resolveMarker(1, 2000), isNull);
      expect(reg.resolveMarker(3, 2000)?.displayName, 'Bravo');
    });
  });

  group('SharedArenaConfig & Cover Level 1 vs Level 2', () {
    test('calibrates, round-trips angles, and serializes obstacles', () {
      final cfg = SharedArenaConfig(arenaId: 'living_room');
      cfg.calibrateFromAnchor(
        anchorYawDeg: 15.0,
        anchorPitchDeg: -5.0,
        anchorDistanceMeters: 2.0,
        detectionMargin: 48.0,
        nowMs: 1234,
      );
      cfg.obstacles.add(CoverManager.defaultBarriers.first);
      expect(cfg.isCalibrated, isTrue);

      final (ay, ap) = cfg.toArenaAngles(25.0, 0.0);
      expect(ay, closeTo(10.0, 1e-6));
      expect(ap, closeTo(5.0, 1e-6));
      final (dy, dp) = cfg.toDeviceAngles(ay, ap);
      expect(dy, closeTo(25.0, 1e-6));
      expect(dp, closeTo(0.0, 1e-6));

      final restored = SharedArenaConfig.fromMap(cfg.toMap());
      expect(restored.arenaId, 'living_room');
      expect(restored.obstacles.length, 1);
      expect(restored.isCalibrated, isTrue);
    });

    test('distinguishes tracking visibility loss from cover occlusion', () {
      const cover = CoverManager(obstacles: [
        CoverObstacle(
          id: 1,
          label: 'Desk',
          yawDegrees: 0,
          pitchDegrees: 0,
          progress: 0.7,
          width: 2.0,
          height: 2.0,
          depth: 0.4,
        ),
      ]);
      final ray = centerRay(0, 0);
      expect(
        cover.evaluateVisibility(
            markerVisible: false, ray: ray, targetDistance: 9.0),
        VisibilityOutcome.visibilityLost,
      );
      expect(
        cover.evaluateVisibility(
            markerVisible: true, ray: ray, targetDistance: 9.0),
        VisibilityOutcome.occludedByCover,
      );
      expect(
        cover.evaluateVisibility(
            markerVisible: true, ray: ray, targetDistance: 2.0),
        VisibilityOutcome.clear,
      );
    });
  });

  group('GameMode, Blaster energy, and Settings defaults', () {
    test('Camera AR modes require markers; Settings mute zeros volume', () {
      expect(GameMode.cameraArDuel.usesCameraMarkers, isTrue);
      expect(GameMode.soloWave.usesCameraMarkers, isFalse);
      expect(BlasterType.smg.magazineSize,
          greaterThan(BlasterType.sniper.magazineSize));

      final s = Settings.current;
      s.audioMuted = true;
      expect(s.effectiveEffectsVolume, 0.0);
      s.resetToDefaults();
      expect(s.audioMuted, isFalse);
      expect(s.effectiveEffectsVolume, greaterThan(0.0));
    });
  });

  testWidgets('RegistrationScreen registers player and shows tag preview',
      (WidgetTester tester) async {
    final reg = RegistrationRegistry();
    await tester.pumpWidget(
      MaterialApp(home: RegistrationScreen(registry: reg, playerId: 0)),
    );
    expect(find.text('Player Registration'), findsOneWidget);
    final listScrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final tagLabel = find.text('tag36h11 ID #0 • ALPHA');
    await tester.scrollUntilVisible(tagLabel, 120, scrollable: listScrollable);
    expect(tagLabel, findsOneWidget);
    final btn = find.text('Confirm Registration');
    await tester.scrollUntilVisible(btn, 120, scrollable: listScrollable);
    await tester.tap(btn);
    await tester.pump();
    expect(reg.all.length, 1);
  });

  testWidgets('ArenaCalibrationScreen calibrates origin and adds cover',
      (WidgetTester tester) async {
    final cfg = SharedArenaConfig();
    await tester.pumpWidget(
      MaterialApp(home: ArenaCalibrationScreen(config: cfg)),
    );
    final setOrigin = find.text('Set Origin Here');
    await tester.ensureVisible(setOrigin);
    await tester.tap(setOrigin);
    await tester.pump();
    expect(cfg.isCalibrated, isTrue);
    final addCover = find.text('Add Cover Barrier');
    await tester.scrollUntilVisible(addCover, 120);
    await tester.tap(addCover);
    await tester.pump();
    expect(cfg.obstacles.length, 1);
  });
}
