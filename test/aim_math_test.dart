import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tabletop_siege/services/aim_service.dart';
import 'package:tabletop_siege/services/clap_service.dart';

void main() {
  group('Angle wrapping and normalization', () {
    test('returns 0 when enemy and player angles match', () {
      expect(normalizeAngleDiff(0.0, 0.0), closeTo(0.0, 1e-6));
      expect(normalizeAngleDiff(45.0, 45.0), closeTo(0.0, 1e-6));
      expect(normalizeAngleDiff(-120.0, -120.0), closeTo(0.0, 1e-6));
    });

    test('wraps cleanly across -180 / +180 boundary', () {
      expect(normalizeAngleDiff(-179.0, 179.0), closeTo(2.0, 1e-6));
      expect(normalizeAngleDiff(179.0, -179.0), closeTo(-2.0, 1e-6));
      expect(normalizeAngleDiff(-170.0, 170.0), closeTo(20.0, 1e-6));
      expect(normalizeAngleDiff(170.0, -170.0), closeTo(-20.0, 1e-6));
    });

    test('always returns values in [-180, 180)', () {
      for (int e = -720; e <= 720; e += 45) {
        for (int m = -360; m <= 360; m += 90) {
          final double diff = normalizeAngleDiff(e.toDouble(), m.toDouble());
          expect(diff, greaterThanOrEqualTo(-180.0));
          expect(diff, lessThan(180.0));
        }
      }
    });
  });

  group('FOV projection and hit detection', () {
    const double screenWidth = 360.0;

    test('projects 0 deg to center and +/-30 deg to screen edges', () {
      expect(projectAngleToScreenX(0.0, screenWidth), closeTo(180.0, 1e-6));
      expect(projectAngleToScreenX(-30.0, screenWidth), closeTo(0.0, 1e-6));
      expect(projectAngleToScreenX(30.0, screenWidth), closeTo(360.0, 1e-6));
    });

    test('projects angles beyond half FOV off-screen', () {
      expect(projectAngleToScreenX(-35.0, screenWidth), lessThan(0.0));
      expect(
          projectAngleToScreenX(35.0, screenWidth), greaterThan(screenWidth));
    });

    test('hit threshold includes the specified six-degree boundary', () {
      expect(isAngleHit(0.0), isTrue);
      expect(isAngleHit(5.99), isTrue);
      expect(isAngleHit(-5.99), isTrue);
      expect(isAngleHit(6.0), isTrue);
      expect(isAngleHit(-6.0), isTrue);
      expect(isAngleHit(12.0), isFalse);
    });
  });

  group('Gyro, drag, and recenter behavior', () {
    test('applyGyroDelta converts rad/s to degrees and subtracts', () {
      // 1 rad/s for 0.5 s = 0.5 rad = ~28.6479 deg
      final double next = applyGyroDelta(0.0, 1.0, 0.5);
      expect(next, closeTo(-0.5 * (180.0 / math.pi), 1e-4));
    });

    test('applyDragDelta pans across full FOV on full-width drag', () {
      final double next = applyDragDelta(0.0, -360.0, 360.0);
      expect(next, closeTo(60.0, 1e-6));
    });

    test('AimService recenter resets heading and drag offset', () {
      final AimService aim = AimService();
      addTearDown(aim.dispose);

      aim.addDragDelta(-90.0, 360.0);
      expect(aim.myAngle, isNot(0.0));
      expect(aim.dragOffset, isNot(0.0));

      aim.recenter();
      expect(aim.myAngle, 0.0);
      expect(aim.dragOffset, 0.0);
    });

    test('AimService toggleMode switches between GYRO and DRAG', () {
      final StreamController<GyroscopeEvent> controller =
          StreamController<GyroscopeEvent>.broadcast();
      final AimService aim = AimService(gyroscopeStream: controller.stream);
      addTearDown(() {
        aim.dispose();
        controller.close();
      });

      expect(aim.mode, AimMode.gyro);
      aim.toggleMode();
      expect(aim.mode, AimMode.drag);
      aim.toggleMode();
      expect(aim.mode, AimMode.gyro);
    });
  });

  group('ClapService threshold evaluator', () {
    test('triggers only for finite readings at or above threshold', () {
      expect(ClapService.shouldTriggerForReading(84.9), isFalse);
      expect(ClapService.shouldTriggerForReading(85.0), isTrue);
      expect(ClapService.shouldTriggerForReading(96.4), isTrue);
      expect(ClapService.shouldTriggerForReading(double.nan), isFalse);
      expect(ClapService.shouldTriggerForReading(double.infinity), isFalse);
    });
  });
}
