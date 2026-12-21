import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';
import '../game/aim_math.dart';
export '../game/aim_math.dart';

enum AimMode {
  auto,
  gyro,
  drag,
  hybrid;

  String get label => const ['Auto', 'Gyro', 'Touch', 'Gyro + touch'][index];
}

class AimService {
  AimService(
      {Stream<GyroscopeEvent>? gyroscopeStream,
      this.sensitivity = 1,
      this.invert = false,
      this.onFallback})
      : _stream = gyroscopeStream;
  final Stream<GyroscopeEvent>? _stream;
  final VoidCallback? onFallback;

  /// Mutable so the settings slider takes effect live (v6).
  double sensitivity;
  final bool invert;
  final modeNotifier = ValueNotifier(AimMode.gyro);
  AimMode get mode => modeNotifier.value;
  AimMode requested = AimMode.auto;
  StreamSubscription<GyroscopeEvent>? _sub;
  Timer? _watch;
  DateTime? _last;
  double myAngle = 0, pitch = 0, dragOffset = 0, _bx = 0, _by = 0;

  /// Wall-clock ms of the last gyro sample (0 = none yet). Drag aim is
  /// always "fresh" because the heading only changes when the player
  /// drags, so staleness only applies to gyro mode.
  int lastGyroSampleMs = 0;
  bool get hasGyroSample => lastGyroSampleMs > 0;

  /// Age of the heading for stale checks; null when gyro never sampled.
  int? headingAgeMs(int nowMs) {
    if (mode == AimMode.drag) return 0;
    if (!hasGyroSample) return null;
    return nowMs - lastGyroSampleMs;
  }
  int _count = 0;
  bool calibrating = false, _paused = false, _disposed = false;
  void start() {
    if (_paused || _disposed || mode == AimMode.drag || _sub != null) return;
    try {
      _arm();
      _sub = (_stream ??
              gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval))
          .listen(_sample,
              onDone: _fallback,
              onError: (Object _) => _fallback(),
              cancelOnError: true);
    } catch (_) {
      _fallback();
    }
  }

  void _arm() {
    _watch?.cancel();
    _watch = Timer(const Duration(seconds: 2), _fallback);
  }

  void _sample(GyroscopeEvent e) {
    if (_disposed ||
        _paused ||
        mode == AimMode.drag ||
        !e.x.isFinite ||
        !e.y.isFinite) {
      return;
    }
    _arm();
    lastGyroSampleMs = DateTime.now().millisecondsSinceEpoch;
    final last = _last;
    _last = e.timestamp;
    if (last == null) return;
    final dt = e.timestamp.difference(last).inMicroseconds / 1e6;
    if (dt <= 0 || dt > 0.1) return;
    if (calibrating &&
        e.x.abs() < .025 &&
        e.y.abs() < .025 &&
        e.z.abs() < .025 &&
        _count < 80) {
      _count++;
      _bx += (e.x - _bx) / _count;
      _by += (e.y - _by) / _count;
    }
    myAngle = applyGyroDelta(myAngle, e.y - _by, dt * sensitivity);
    _vertical((e.x - _bx) * dt * sensitivity / radians);
  }

  void _vertical(double delta) {
    pitch = (pitch + (invert ? -delta : delta)).clamp(-30.0, 30.0);
  }

  void _fallback() {
    if (_paused || _disposed || mode == AimMode.drag) return;
    select(AimMode.drag);
    onFallback?.call();
  }

  void select(AimMode next) {
    if (_disposed) return;
    requested = next;
    modeNotifier.value = next == AimMode.auto ? AimMode.gyro : next;
    if (mode == AimMode.drag) {
      _stop();
    } else {
      start();
    }
  }

  void toggleMode() =>
      select(mode == AimMode.drag ? AimMode.gyro : AimMode.drag);
  void addDragDelta(double dx, double width, [double dy = 0]) {
    if (_disposed || _paused || width <= 0 || requested == AimMode.gyro) return;
    final old = myAngle;
    myAngle = applyDragDelta(old, dx * sensitivity, width);
    dragOffset = wrapAngleDegrees(dragOffset + myAngle - old);
    _vertical(dy * 60 * sensitivity / width);
  }

  /// Calibration: the direction the player faces right now becomes
  /// heading 0 (facing opponent / arena centre).
  void recenter() {
    myAngle = pitch = dragOffset = 0;
    _last = null;
    calibrating = false;
  }

  void _stop() {
    _watch?.cancel();
    _sub?.cancel();
    _sub = null;
    _last = null;
  }

  void pause() {
    _paused = true;
    _stop();
  }

  void resume() {
    _paused = false;
    start();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stop();
    modeNotifier.dispose();
  }
}
