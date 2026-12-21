import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tabletop_siege/screens/marker_ar_screen.dart';
import 'package:tabletop_siege/services/marker_tracker.dart';
import 'package:tabletop_siege/services/native_vision_service.dart';
import 'package:tabletop_siege/services/tracking_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NativeVisionService frame parsing & marker filtering', () {
    test('parses native detection map, accepts registered tags, rejects unknown',
        () {
      final service = NativeVisionService();
      addTearDown(service.dispose);

      final frame = VisionFrame.fromMap(<Object?, Object?>{
        'frameW': 640,
        'frameH': 480,
        'rotationDeg': 90,
        'analysisMs': 18.4,
        'fps': 12.2,
        'nativeAvailable': true,
        'timestampMs': 1000,
        'markers': <Object?>[
          <Object?, Object?>{
            'id': NativeVisionService.bravoPlayerTagId,
            'registered': true,
            'margin': 48.0,
            'cx': 0.5,
            'cy': 0.5,
            'corners': <double>[0.4, 0.4, 0.6, 0.4, 0.6, 0.6, 0.4, 0.6],
            'yawDeg': 0.5,
            'pitchDeg': -0.2,
            'distMeters': 2.1,
          },
          <Object?, Object?>{
            'id': 99, // unknown marker
            'registered': false,
            'margin': 55.0,
            'cx': 0.2,
            'cy': 0.3,
            'corners': <double>[0.15, 0.25, 0.25, 0.25, 0.25, 0.35, 0.15, 0.35],
            'yawDeg': -18.0,
            'pitchDeg': 4.0,
            'distMeters': 1.5,
          },
        ],
      });

      service.ingestFrame(frame);

      expect(service.nativeAvailable, isTrue);
      expect(service.markerTracker.activeTarget(1)?.label, 'Bravo Player');
      expect(service.markerTracker.activeTarget(1)?.role, MarkerRole.player);
      expect(service.markerTracker.activeTarget(99), isNull);
      expect(service.rejectedUnknownCountNotifier.value, 1);
      expect(service.trackingManager.state, TrackingState.tracking);
    });

    test('expires obscured markers and transitions tracking state to lost', () {
      final service = NativeVisionService();
      addTearDown(service.dispose);

      service.ingestFrame(const VisionFrame(
        frameWidth: 640,
        frameHeight: 480,
        rotationDeg: 0,
        analysisMs: 12,
        fps: 12,
        nativeAvailable: true,
        timestampMs: 100,
        markers: <DetectedMarker>[
          DetectedMarker(
            id: 0,
            registered: true,
            margin: 50,
            cx: 0.5,
            cy: 0.5,
            corners: <double>[],
            yawDeg: 0,
            pitchDeg: 0,
            distMeters: 1.8,
          ),
        ],
      ));
      expect(service.markerTracker.activeTarget(0), isNotNull);
      expect(service.trackingManager.state, TrackingState.tracking);

      // Simulate missing marker frames past stale timeout (>450ms) and lost (>2s).
      for (int i = 1; i <= 25; i++) {
        service.ingestFrame(VisionFrame(
          frameWidth: 640,
          frameHeight: 480,
          rotationDeg: 0,
          analysisMs: 10,
          fps: 12,
          nativeAvailable: true,
          timestampMs: 100 + i * 100,
          markers: const <DetectedMarker>[],
        ));
      }
      expect(service.markerTracker.activeTarget(0), isNull);
      expect(service.trackingManager.state, TrackingState.lost);

      // Reacquire marker -> tracking recovers cleanly.
      service.ingestFrame(const VisionFrame(
        frameWidth: 640,
        frameHeight: 480,
        rotationDeg: 0,
        analysisMs: 11,
        fps: 12,
        nativeAvailable: true,
        timestampMs: 3000,
        markers: <DetectedMarker>[
          DetectedMarker(
            id: 0,
            registered: true,
            margin: 52,
            cx: 0.5,
            cy: 0.5,
            corners: <double>[],
            yawDeg: 0,
            pitchDeg: 0,
            distMeters: 1.7,
          ),
        ],
      ));
      expect(service.trackingManager.state, TrackingState.tracking);
    });

    test('handles denied camera permission gracefully without crashing',
        () async {
      final service = NativeVisionService(
        permissionCheck: () async => PermissionStatus.denied,
        permissionRequest: () async => PermissionStatus.denied,
      );
      addTearDown(service.dispose);

      await service.start();
      expect(service.statusNotifier.value, VisionStatus.permissionDenied);
      expect(service.textureIdNotifier.value, isNull);
    });

    test('handles missing native plugin channel failure cleanly', () async {
      const channel = MethodChannel('siege/vision_missing_test');
      final service = NativeVisionService(
        methodChannel: channel,
        permissionCheck: () async => PermissionStatus.granted,
      );
      addTearDown(service.dispose);

      await service.start();
      expect(service.statusNotifier.value, VisionStatus.unavailable);
    });
  });

  testWidgets('MarkerArScreen renders fallback grid, telemetry, and fire action',
      (WidgetTester tester) async {
    final service = NativeVisionService(
      permissionCheck: () async => PermissionStatus.denied,
      permissionRequest: () async => PermissionStatus.denied,
    );
    addTearDown(service.dispose);
    await service.start();

    await tester.pumpWidget(
      MaterialApp(
        home: MarkerArScreen(visionService: service),
      ),
    );

    expect(find.textContaining('CAMERA FALLBACK GRID'), findsOneWidget);
    expect(find.text('Register Cover'), findsOneWidget);
    expect(find.text('FIRE'), findsOneWidget);
    expect(find.textContaining('REJ 0'), findsOneWidget);
  });
}
