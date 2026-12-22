import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tabletop_siege/game/camera_shot_validator.dart';
import 'package:tabletop_siege/game/cover.dart';
import 'package:tabletop_siege/game/duel.dart';
import 'package:tabletop_siege/game/heading_targeting.dart';
import 'package:tabletop_siege/game/person_gate.dart';
import 'package:tabletop_siege/network/client.dart';
import 'package:tabletop_siege/screens/duel_arena_screen.dart';
import 'package:tabletop_siege/screens/marker_ar_screen.dart';
import 'package:tabletop_siege/services/marker_tracker.dart';
import 'package:tabletop_siege/services/native_vision_service.dart';
import 'package:tabletop_siege/services/registration.dart';
import 'package:tabletop_siege/services/tracking_manager.dart';

MarkerTracker _defaultTracker({int nowMs = 1000}) {
  final tracker = MarkerTracker()
    ..register(VisualMarker(
        id: 0, role: MarkerRole.player, label: 'Alpha', ownerPlayerId: 0))
    ..register(VisualMarker(
        id: 1, role: MarkerRole.player, label: 'Bravo', ownerPlayerId: 1))
    ..register(VisualMarker(
        id: 2, role: MarkerRole.player, label: 'Charlie', ownerPlayerId: 2))
    ..register(VisualMarker(
        id: 3, role: MarkerRole.player, label: 'Delta', ownerPlayerId: 3))
    ..register(VisualMarker(id: 20, role: MarkerRole.cover, label: 'Cover L'));
  tracker.observe(
    id: 0,
    confidence: 0.9,
    yawDegrees: 0,
    pitchDegrees: 0,
    distanceMeters: 2.0,
    nowMs: nowMs,
  );
  tracker.observe(
    id: 1,
    confidence: 0.9,
    yawDegrees: 0,
    pitchDegrees: 0,
    distanceMeters: 3.0,
    nowMs: nowMs,
  );
  tracker.observe(
    id: 2,
    confidence: 0.9,
    yawDegrees: 0,
    pitchDegrees: 0,
    distanceMeters: 3.0,
    nowMs: nowMs,
  );
  tracker.observe(
    id: 20,
    confidence: 0.9,
    yawDegrees: 0,
    pitchDegrees: 0,
    distanceMeters: 1.5,
    nowMs: nowMs,
  );
  return tracker;
}

DetectedMarker _quadMarker({
  required int id,
  required double cx,
  required double cy,
  double halfW = 0.06,
  double halfH = 0.06,
  bool registered = true,
  double margin = 50.0,
  double distMeters = 3.0,
}) {
  return DetectedMarker(
    id: id,
    registered: registered,
    margin: margin,
    cx: cx,
    cy: cy,
    corners: <double>[
      cx - halfW, cy - halfH,
      cx + halfW, cy - halfH,
      cx + halfW, cy + halfH,
      cx - halfW, cy + halfH,
    ],
    yawDeg: 0,
    pitchDeg: 0,
    distMeters: distMeters,
  );
}

VisionFrame _frame({
  List<DetectedMarker> markers = const <DetectedMarker>[],
  List<PersonBox> persons = const <PersonBox>[],
  int rotationDeg = 0,
  int timestampMs = 1000,
  int personsTimestampMs = 1000,
}) =>
    VisionFrame(
      frameWidth: 640,
      frameHeight: 480,
      rotationDeg: rotationDeg,
      analysisMs: 12,
      fps: 15,
      nativeAvailable: true,
      markers: markers,
      persons: persons,
      personDetectionAvailable: true,
      timestampMs: timestampMs,
      personsTimestampMs: personsTimestampMs,
    );

void main() {
  group('Geometry & preview coordinate alignment', () {
    test('fitCameraPreviewRect preserves aspect ratio centered in container',
        () {
      // Portrait 9:16 camera on tall 360x800 phone -> letterboxed vertically.
      final rect = fitCameraPreviewRect(const Size(360, 800), 9 / 16);
      expect(rect.width, closeTo(360, 0.01));
      expect(rect.height, closeTo(640, 0.01));
      expect(rect.top, closeTo(80, 0.01));
      expect(rect.center.dx, closeTo(180, 0.01));
      expect(rect.center.dy, closeTo(400, 0.01));

      // Landscape 4:3 camera on wide 1600x900 phone -> pillarboxed horizontally.
      final wide = fitCameraPreviewRect(const Size(1600, 900), 4 / 3);
      expect(wide.height, closeTo(900, 0.01));
      expect(wide.width, closeTo(1200, 0.01));
      expect(wide.left, closeTo(200, 0.01));
    });

    test('pointInQuad accepts inside points and rejects empty air outside', () {
      const quad = <(double, double)>[
        (0.45, 0.45),
        (0.55, 0.45),
        (0.55, 0.55),
        (0.45, 0.55),
      ];
      expect(pointInQuad(0.5, 0.5, quad, padding: 0.01), isTrue);
      expect(pointInQuad(0.455, 0.5, quad, padding: 0.01), isTrue);
      // Well outside quad (even though previously inside 0.22 / 0.48 circle!)
      expect(pointInQuad(0.62, 0.5, quad, padding: 0.01), isFalse);
      expect(pointInQuad(0.35, 0.35, quad, padding: 0.01), isFalse);
    });

    test('BodySegment capsules reject empty air between outstretched arm and hip',
        () {
      const person = PersonBox(
        left: 0.2,
        top: 0.1,
        right: 0.8,
        bottom: 0.9,
        headX: 0.5,
        headY: 0.18,
        confidence: 0.9,
        segments: <BodySegment>[
          // Head
          BodySegment(x1: 0.5, y1: 0.18, x2: 0.5, y2: 0.18, radius: 0.05),
          // Torso spine
          BodySegment(x1: 0.5, y1: 0.26, x2: 0.5, y2: 0.58, radius: 0.07),
          // Outstretched right arm
          BodySegment(x1: 0.56, y1: 0.28, x2: 0.78, y2: 0.28, radius: 0.03),
        ],
      );
      // On torso -> hit.
      expect(person.containsPoint(0.5, 0.42), isTrue);
      // On outstretched arm -> hit.
      expect(person.containsPoint(0.72, 0.28), isTrue);
      // On empty space under the outstretched arm (inside AABB!) -> MISS!
      expect(person.containsPoint(0.72, 0.50), isFalse);
      // In empty air above head -> NOT headshot, NOT hit.
      expect(person.isPointOnHead(0.5, 0.05), isFalse);
      // Directly on head -> headshot.
      expect(person.isPointOnHead(0.5, 0.18), isTrue);
    });
  });

  group('CameraShotValidator strict hit/miss/occlusion rules', () {
    test('direct hit inside enemy AprilTag quad is confirmedHit', () {
      final tracker = _defaultTracker();
      final res = CameraShotValidator.evaluate(
        frame: _frame(markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5)]),
        tracker: tracker,
        frameAgeMs: 20,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(res.outcome, CameraShotOutcome.confirmedHit);
      expect(res.isHit, isTrue);
      expect(res.targetId, 1);
      expect(res.markerLock, isTrue);
    });

    test('off-center enemy marker (empty air at crosshair) is a MISS', () {
      final tracker = _defaultTracker();
      // Marker sits at x=0.68 (would have HIT under old 0.22 / 0.48 circle!).
      final res = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.68, cy: 0.5, halfW: 0.06)],
        ),
        tracker: tracker,
        frameAgeMs: 20,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(res.outcome, CameraShotOutcome.noTarget);
      expect(res.isHit, isFalse);
    });

    test('unregistered marker and low-confidence marker are rejected', () {
      final tracker = _defaultTracker();
      final unk = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 99, cx: 0.5, cy: 0.5, registered: false)],
        ),
        tracker: tracker,
        frameAgeMs: 20,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(unk.outcome, CameraShotOutcome.unregisteredTarget);
      expect(unk.isHit, isFalse);

      final lowConf = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5, margin: 8.0)],
        ),
        tracker: tracker,
        frameAgeMs: 20,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(lowConf.outcome, CameraShotOutcome.noTarget);
      expect(lowConf.isHit, isFalse);
    });

    test('self marker and teammate marker in 2v2 team mode are rejected', () {
      final tracker = _defaultTracker();
      final duel = DuelMatch(
        {0: 'A1', 1: 'B1', 2: 'A2', 3: 'B2'},
        teams: {0: 0, 1: 1, 2: 0, 3: 1},
      );
      final selfShot = CameraShotValidator.evaluate(
        frame: _frame(markers: [_quadMarker(id: 0, cx: 0.5, cy: 0.5)]),
        tracker: tracker,
        duel: duel,
        shooterId: 0,
        shooterTeam: 0,
      );
      expect(selfShot.outcome, CameraShotOutcome.friendlyTarget);
      expect(selfShot.isHit, isFalse);

      final teamShot = CameraShotValidator.evaluate(
        frame: _frame(markers: [_quadMarker(id: 2, cx: 0.5, cy: 0.5)]),
        tracker: tracker,
        duel: duel,
        shooterId: 0,
        shooterTeam: 0,
      );
      expect(teamShot.outcome, CameraShotOutcome.friendlyTarget);
      expect(teamShot.isHit, isFalse);
    });

    test('expired or disconnected player in RegistrationRegistry is rejected', () {
      final tracker = _defaultTracker(nowMs: 1000);
      final registry = RegistrationRegistry()
        ..register(
          sessionId: 'sess-b1',
          playerId: 1,
          displayName: 'Bravo',
          markerId: 1,
          team: SquadTeam.bravo,
          nowMs: 1000,
        )
        ..setConnected(1, false);
      final res = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5)],
          timestampMs: 1000,
        ),
        tracker: tracker,
        registry: registry,
        nowMs: 1050,
        frameAgeMs: 50,
        shooterId: 0,
        shooterTeam: 0,
      );
      expect(res.outcome, CameraShotOutcome.unregisteredTarget);
      expect(res.isHit, isFalse);
    });

    test('closer cover marker blocks shot; cover behind target does NOT block',
        () {
      final tracker = _defaultTracker();
      final blocked = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [
            _quadMarker(id: 1, cx: 0.5, cy: 0.5, distMeters: 4.0),
            _quadMarker(id: 20, cx: 0.5, cy: 0.5, distMeters: 1.5),
          ],
        ),
        tracker: tracker,
        frameAgeMs: 10,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(blocked.outcome, CameraShotOutcome.occludedByCover);
      expect(blocked.isHit, isFalse);
      expect(blocked.blockerId, 20);

      final clear = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [
            _quadMarker(id: 1, cx: 0.5, cy: 0.5, distMeters: 2.0),
            _quadMarker(id: 20, cx: 0.5, cy: 0.5, distMeters: 5.0),
          ],
        ),
        tracker: tracker,
        frameAgeMs: 10,
        trackingState: TrackingState.tracking,
        shooterId: 0,
      );
      expect(clear.outcome, CameraShotOutcome.confirmedHit);
      expect(clear.isHit, isTrue);
    });

    test('Level 2 CoverObstacle cuboid blocks shot strictly in front of target',
        () {
      final tracker = _defaultTracker();
      const barrier = CoverObstacle(
        id: 7,
        label: 'Box',
        yawDegrees: 0,
        pitchDegrees: 0,
        progress: 0.7, // closer than enemy at 6 m
        width: 1.2,
        height: 1.2,
        depth: 0.4,
      );
      final blocked = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5, distMeters: 8.5)],
        ),
        tracker: tracker,
        arenaObstacles: const [barrier],
        shooterId: 0,
      );
      expect(blocked.outcome, CameraShotOutcome.occludedByCover);
      expect(blocked.blockerId, 7);
      expect(blocked.isHit, isFalse);
    });

    test('bystander under crosshair when enemy marker is elsewhere is REJECTED',
        () {
      final tracker = _defaultTracker();
      const bystander = PersonBox(
        left: 0.35,
        top: 0.2,
        right: 0.65,
        bottom: 0.9,
        headX: 0.5,
        headY: 0.28,
        confidence: 0.95,
      );
      final res = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.85, cy: 0.5, halfW: 0.04)],
          persons: const [bystander],
        ),
        tracker: tracker,
        allowTaglessPerson: true,
        fallbackTargetId: 1,
        shooterId: 0,
      );
      expect(res.outcome, CameraShotOutcome.unrelatedPerson);
      expect(res.isHit, isFalse);
    });

    test('stale frame, lost tracking, and stale person box are rejected', () {
      final tracker = _defaultTracker();
      final staleFrame = CameraShotValidator.evaluate(
        frame: _frame(markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5)]),
        tracker: tracker,
        frameAgeMs: 800,
        shooterId: 0,
      );
      expect(staleFrame.outcome, CameraShotOutcome.staleTracking);
      expect(staleFrame.isHit, isFalse);

      final lost = CameraShotValidator.evaluate(
        frame: _frame(markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5)]),
        tracker: tracker,
        trackingState: TrackingState.lost,
        shooterId: 0,
      );
      expect(lost.outcome, CameraShotOutcome.staleTracking);
      expect(lost.isHit, isFalse);

      const p = PersonBox(
        left: 0.3,
        top: 0.2,
        right: 0.7,
        bottom: 0.9,
        confidence: 0.9,
      );
      final stalePerson = CameraShotValidator.evaluate(
        frame: _frame(persons: const [p]),
        tracker: tracker,
        personsAgeMs: 400,
        allowTaglessPerson: true,
        fallbackTargetId: 1,
        heading: const HeadingShotResult(HeadingShotOutcome.coneHit),
      );
      expect(stalePerson.outcome, CameraShotOutcome.noTarget);
      expect(stalePerson.isHit, isFalse);
    });

    test('registered opponent marker + enclosing PersonBox allows accurate body & head hits',
        () {
      final tracker = _defaultTracker();
      const enemyBody = PersonBox(
        left: 0.35,
        top: 0.2,
        right: 0.65,
        bottom: 0.9,
        headX: 0.5,
        headY: 0.28,
        confidence: 0.9,
      );
      // Aim directly at opponent's head while tag is on their chest (y=0.52).
      final headHit = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.52, halfW: 0.05)],
          persons: const [enemyBody],
        ),
        tracker: tracker,
        aimX: 0.5,
        aimY: 0.28,
        shooterId: 0,
      );
      expect(headHit.outcome, CameraShotOutcome.confirmedHit);
      expect(headHit.headshot, isTrue);
      expect(headHit.targetId, 1);

      // Aim in empty air outside body -> miss even though opponent is visible.
      final airMiss = CameraShotValidator.evaluate(
        frame: _frame(
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.52, halfW: 0.05)],
          persons: const [enemyBody],
        ),
        tracker: tracker,
        aimX: 0.20,
        aimY: 0.50,
        shooterId: 0,
      );
      expect(airMiss.outcome, CameraShotOutcome.noTarget);
      expect(airMiss.isHit, isFalse);
    });

    test('tagless person hit respects calibrated heading cone', () {
      final tracker = _defaultTracker();
      const body = PersonBox(
        left: 0.35,
        top: 0.2,
        right: 0.65,
        bottom: 0.9,
        confidence: 0.9,
      );
      final away = CameraShotValidator.evaluate(
        frame: _frame(persons: const [body]),
        tracker: tracker,
        allowTaglessPerson: true,
        fallbackTargetId: 1,
        heading: const HeadingShotResult(HeadingShotOutcome.coneMiss),
      );
      expect(away.outcome, CameraShotOutcome.notOpponent);
      expect(away.isHit, isFalse);
    });

    test('rotated 90 deg marker coordinates match display crosshair', () {
      final tracker = _defaultTracker();
      // Sensor (0.5, 0.5) rotates to display (0.5, 0.5) at 90 deg.
      final hit = CameraShotValidator.evaluate(
        frame: _frame(
          rotationDeg: 90,
          markers: [_quadMarker(id: 1, cx: 0.5, cy: 0.5)],
        ),
        tracker: tracker,
        shooterId: 0,
      );
      expect(hit.isHit, isTrue);
      // Sensor (0.2, 0.5) rotates to display (0.5, 0.2) -> far above crosshair!
      final miss = CameraShotValidator.evaluate(
        frame: _frame(
          rotationDeg: 90,
          markers: [_quadMarker(id: 1, cx: 0.2, cy: 0.5)],
        ),
        tracker: tracker,
        shooterId: 0,
      );
      expect(miss.isHit, isFalse);
    });
  });

  group('Widget integration: no damage on miss, damage on confirmed hit', () {
    testWidgets('MarkerArScreen ignores missed off-center shot (no damage)',
        (WidgetTester tester) async {
      final service = NativeVisionService(
        permissionCheck: () async => PermissionStatus.denied,
        permissionRequest: () async => PermissionStatus.denied,
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(
        MaterialApp(home: MarkerArScreen(visionService: service)),
      );
      // Ingest right before firing so frameAgeMs is guaranteed fresh (<450ms).
      service.ingestFrame(_frame(
        markers: [_quadMarker(id: 1, cx: 0.68, cy: 0.50, halfW: 0.05)],
      ));
      await tester.pump();
      await tester.tap(find.text('FIRE'));
      await tester.pump();
      expect(find.textContaining('Hits: 0'), findsOneWidget);
      expect(find.textContaining('OPP HP 100/100'), findsOneWidget);
      expect(find.textContaining('MISS'), findsOneWidget);
    });

    testWidgets('MarkerArScreen counts confirmed hit on centered opponent tag',
        (WidgetTester tester) async {
      final service = NativeVisionService(
        permissionCheck: () async => PermissionStatus.denied,
        permissionRequest: () async => PermissionStatus.denied,
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(
        MaterialApp(home: MarkerArScreen(visionService: service)),
      );
      service.ingestFrame(_frame(
        timestampMs: 1100,
        markers: [_quadMarker(id: 1, cx: 0.50, cy: 0.50, halfW: 0.06)],
      ));
      await tester.pump();
      await tester.tap(find.text('FIRE'));
      await tester.pump();
      expect(find.textContaining('Hits: 1'), findsOneWidget);
      expect(find.textContaining('OPP #1 HP'), findsOneWidget);
    });

    testWidgets('DuelArenaScreen rejects off-center enemy marker (no damage)',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final service = NativeVisionService();
      addTearDown(service.dispose);
      final client = Client('Me', 0, manual: true)
        ..duelMode = true
        ..started = true
        ..joined = true
        ..duel = DuelMatch({0: 'Me', 1: 'Sohail'});

      // Enemy marker at x=0.75 (would have HIT under old 0.48 circle!).
      service.ingestFrame(_frame(
        markers: [_quadMarker(id: 1, cx: 0.75, cy: 0.50, halfW: 0.05)],
      ));

      await tester.pumpWidget(
        MaterialApp(
          home: DuelArenaScreen(client: client, visionService: service),
        ),
      );
      await tester.pump();
      expect(find.textContaining('NO TARGET'), findsWidgets);
      await tester.tap(find.text('FIRE'));
      await tester.pump();
      // Opponent HP stays untouched at 100.
      expect(client.duel!.player(1)!.hp, 100);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
