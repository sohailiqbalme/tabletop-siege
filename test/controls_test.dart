import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/simulation.dart';
import 'package:tabletop_siege/services/aim_service.dart';
import 'package:tabletop_siege/services/camera_service.dart';
import 'package:tabletop_siege/services/clap_service.dart';

void main() {
  test('projection, ellipse and deterministic ties', () {
    for (final w in [220.0, 420.0, 1080.0]) {
      expect(projectAngleToScreenX(179, w).isFinite, isFalse);
      expect(projectY(verticalFov(w, 600) / 2, w, 600), closeTo(0, 1e-8));
    }
    final a = Enemy()
      ..reset(type: EnemyType.drone, angle: -179, travelDuration: 1, id: 2);
    final b = Enemy()
      ..reset(type: EnemyType.drone, angle: 177, travelDuration: 1, id: 1);
    expect(choose([a, b], 179, 0), b);
    a.progress = .5;
    expect(choose([b, a], 179, 0), a);
    expect(isAngleHit(0, 5), isTrue);
    expect(isAngleHit(.001, 5), isFalse);
    expect(isAngleHit(6.00001), isFalse);
  });
  testWidgets('zero samples, gap, clamp, failure, switch continuity',
      (tester) async {
    final stream = StreamController<GyroscopeEvent>.broadcast(sync: true);
    final a = AimService(gyroscopeStream: stream.stream)..start();
    void post(int ms, double x) => stream
        .add(GyroscopeEvent(x, -x, 0, DateTime.fromMillisecondsSinceEpoch(ms)));
    post(0, 0);
    await tester.pump(const Duration(seconds: 1));
    post(20, 0);
    await tester.pump(const Duration(milliseconds: 1200));
    expect(a.mode, AimMode.gyro);
    post(400, 1);
    expect(a.pitch, 0);
    post(450, 1);
    expect(a.pitch, closeTo(2.865, .001));
    expect(a.myAngle, closeTo(a.pitch, .001));
    final yaw = a.myAngle;
    a.select(AimMode.hybrid);
    expect(a.myAngle, yaw);
    a.addDragDelta(0, 100, 500);
    expect(a.pitch, 30);
    stream.addError(StateError('gone'));
    expect(a.mode, AimMode.drag);
    expect(a.myAngle, yaw);
    a.recenter();
    expect(a.pitch, 0);
    a.dispose();
    a.dispose();
    await stream.close();
  });
  testWidgets('silent sensor falls back once, ignores delayed samples',
      (tester) async {
    var n = 0;
    final stream = StreamController<GyroscopeEvent>.broadcast();
    final a = AimService(gyroscopeStream: stream.stream, onFallback: () => n++)
      ..start();
    await tester.pump(const Duration(seconds: 2));
    expect(a.mode, AimMode.drag);
    stream.add(GyroscopeEvent(2, 2, 2, DateTime.now()));
    await tester.pump();
    expect(n, 1);
    a.dispose();
    await stream.close();
  });
  test('permission denial, interrupted initialization, repeated disposal',
      () async {
    final gate = Completer<PermissionStatus>();
    final c = CameraService(check: () => gate.future);
    final first = c.initialize();
    await Future<void>.delayed(Duration.zero);
    await c.pause();
    final second = c.resume();
    gate.complete(PermissionStatus.denied);
    await first;
    await second;
    expect(c.status, CameraStatus.denied);
    await c.dispose();
    await c.dispose();
    final mic = ClapService(
        check: () async => PermissionStatus.denied,
        noiseStreamFactory: () => throw StateError('denied'));
    await mic.start(onClap: () => fail('noise'));
    expect(mic.isListening, isFalse);
    mic.dispose();
    mic.dispose();
  });
  test('clock, solo win and loss, shield freeze and timed drill', () {
    var time = 0;
    final w = Simulation(seed: 2);
    final clock = FixedClock(() => time)..reset();
    time = 1000000;
    clock.pump(w.step);
    expect(w.tick, 30);
    final slot = w.enemies.first;
    final p = slot.progress;
    expect(w.shield(), isTrue);
    expect(w.shield(), isFalse);
    for (var i = 0; i < 119; i++) {
      w.step();
    }
    expect(slot.progress, p);
    for (var i = 0; i < 3000 && !w.ended; i++) {
      w.step();
      for (final e in w.enemies) {
        if (e.active) w.fire(e.angle, e.pitch);
      }
    }
    expect(w.kills, 24);
    expect(w.hp, 100);
    expect(w.ended, isTrue);
    final loss = Simulation(seed: 4);
    for (var i = 0; i < 3000; i++) {
      loss.step();
    }
    expect(loss.hp, 0);
    expect(loss.ended, isTrue);
    final practice = Simulation(seed: 1, practice: true);
    for (var i = 0; i < 601; i++) {
      practice.step();
    }
    expect(practice.tick, 600);
    expect(practice.ended, isTrue);
  });
}
