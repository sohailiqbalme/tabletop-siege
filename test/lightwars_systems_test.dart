import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Simulation;
import 'package:tabletop_siege/game/blaster.dart';
import 'package:tabletop_siege/game/cover.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/model_geometry.dart';
import 'package:tabletop_siege/game/simulation.dart';
import 'package:tabletop_siege/screens/diagnostics_screen.dart';
import 'package:tabletop_siege/services/device_capability.dart';
import 'package:tabletop_siege/services/marker_tracker.dart';
import 'package:tabletop_siege/services/tracking_manager.dart';

void main() {
  group('DeviceCapabilityManager profiles', () {
    test('classifies Lite when RAM low, lowRamDevice, or gyro missing', () {
      expect(
        classifyQualityProfile(
          totalRamMb: 2048,
          lowRamDevice: false,
          hasGyroscope: true,
          arCoreInstalled: false,
        ),
        QualityProfile.lite,
      );
      expect(
        classifyQualityProfile(
          totalRamMb: 6144,
          lowRamDevice: false,
          hasGyroscope: false,
          arCoreInstalled: true,
        ),
        QualityProfile.lite,
      );
      expect(
        classifyQualityProfile(
          totalRamMb: 4096,
          lowRamDevice: true,
          hasGyroscope: true,
          arCoreInstalled: false,
        ),
        QualityProfile.lite,
      );
    });

    test('classifies Standard and Advanced accurately', () {
      expect(
        classifyQualityProfile(
          totalRamMb: 4096,
          lowRamDevice: false,
          hasGyroscope: true,
          arCoreInstalled: false,
        ),
        QualityProfile.standard,
      );
      expect(
        classifyQualityProfile(
          totalRamMb: 8192,
          lowRamDevice: false,
          hasGyroscope: true,
          arCoreInstalled: true,
        ),
        QualityProfile.advanced,
      );
    });
  });

  group('TrackingManager state transitions', () {
    test('transitions tracking -> degraded -> lost -> recovering -> tracking',
        () {
      final tm = TrackingManager();
      addTearDown(tm.dispose);

      expect(tm.state, TrackingState.tracking);
      tm.onReferenceMissing(0.8);
      expect(tm.state, TrackingState.degraded);
      expect(tm.state.allowsInteraction, isTrue);

      tm.onReferenceMissing(1.5);
      expect(tm.state, TrackingState.lost);
      expect(tm.state.allowsInteraction, isFalse);

      tm.beginRecovery();
      expect(tm.state, TrackingState.recovering);

      tm.onReferenceSeen(0.9);
      expect(tm.state, TrackingState.tracking);
    });
  });

  group('CoverManager Level 2 occlusion', () {
    test('blocks shots when registered cover sits in front of enemy', () {
      const barrier = CoverObstacle(
        id: 1,
        label: 'Box',
        yawDegrees: 0,
        pitchDegrees: 0,
        progress: 0.7, // closer than enemy at progress 0.0
        width: 2.0,
        height: 2.0,
        depth: 0.4,
      );
      const cover = CoverManager(obstacles: [barrier]);
      final ray = centerRay(0, 0);
      expect(cover.isBlocked(ray, 9.0), isTrue);
      // Enemy in front of cover is NOT blocked.
      expect(cover.isBlocked(ray, 2.0), isFalse);
      // Side shot misses cover completely.
      expect(cover.isBlocked(centerRay(35, 0), 9.0), isFalse);

      final sim = Simulation(seed: 1, practice: true, cover: cover);
      sim.enemies.first
          .reset(type: EnemyType.drone, angle: 0, travelDuration: 8, id: 1);
      String? lastEffect;
      sim.effect = (name, _, __) => lastEffect = name;
      sim.fire(0, 0);
      expect(lastEffect, 'armor');
      expect(sim.enemies.first.active, isTrue);
    });
  });

  group('BlasterType loadout', () {
    test('Viper Rail deals 2 damage and takes longer cooldown than M416', () {
      expect(BlasterType.viperBurst.damage, 2);
      expect(BlasterType.viperBurst.cooldownMs,
          greaterThan(BlasterType.m416Pulse.cooldownMs));
      expect(BlasterType.scatterArc.hitBonusDegrees, greaterThan(0));
    });
  });

  group('MarkerTracker session registry', () {
    test('ignores unknown markers and expires obscured ones', () {
      final tracker = MarkerTracker();
      tracker.register(VisualMarker(
        id: 12,
        role: MarkerRole.player,
        label: 'Bravo',
        ownerPlayerId: 1,
      ));

      expect(
        tracker.observe(
          id: 99,
          confidence: 0.9,
          yawDegrees: 0,
          pitchDegrees: 0,
          distanceMeters: 2.0,
          nowMs: 100,
        ),
        isFalse,
      );
      expect(
        tracker.observe(
          id: 12,
          confidence: 0.85,
          yawDegrees: 5,
          pitchDegrees: 0,
          distanceMeters: 3.0,
          nowMs: 100,
        ),
        isTrue,
      );
      expect(tracker.activeTarget(12)?.label, 'Bravo');

      tracker.expireStale(700, timeoutMs: 450);
      expect(tracker.activeTarget(12), isNull);
    });
  });

  testWidgets('DiagnosticsScreen renders profile, hardware, and sensors',
      (WidgetTester tester) async {
    const caps = DeviceCapabilities(
      manufacturer: 'TestCo',
      model: 'BudgetPhone',
      sdkInt: 33,
      cpuCores: 4,
      totalRamMb: 2800,
      availRamMb: 1100,
      lowRamDevice: false,
      glesVersion: '3.2',
      hasBackCamera: true,
      hasGyroscope: false,
      hasAccelerometer: true,
      hasMagnetometer: false,
      hasMicrophone: true,
      arCoreInstalled: false,
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: DiagnosticsScreen(initialCapabilities: caps),
      ),
    );

    expect(find.text('Device Diagnostics'), findsOneWidget);
    expect(find.text('LITE'), findsOneWidget);
    expect(find.text('TestCo BudgetPhone'), findsOneWidget);
    expect(find.text('Missing (Touch mode)'), findsOneWidget);
  });
}
