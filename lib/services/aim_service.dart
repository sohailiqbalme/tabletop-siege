import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// Horizontal field of view mapped across the portrait screen width.
const double cameraFovDegrees = 60.0;

/// Maximum signed angular error (degrees) that counts as a hit on Fire.
const double hitAngleThresholdDegrees = 6.0;

/// Control mode driving player heading.
enum AimMode {
  gyro,
  drag,
}

/// Wraps an angle in degrees into the canonical `[-180, 180)` interval.
double wrapAngleDegrees(double angle) {
  double wrapped = (angle + 180.0) % 360.0;
  if (wrapped < 0) wrapped += 360.0;
  return wrapped - 180.0;
}

/// Shortest signed angular difference `(enemyAngle - myAngle)` in `[-180, 180)`.
double normalizeAngleDiff(double enemyAngle, double myAngle) {
  double diff = (enemyAngle - myAngle + 180.0) % 360.0;
  if (diff < 0) diff += 360.0;
  return diff - 180.0;
}

/// Projects an angular offset in degrees onto horizontal screen X coordinates.
double projectAngleToScreenX(
  double diffDegrees,
  double screenWidth, {
  double fovDegrees = cameraFovDegrees,
}) {
  return (screenWidth / 2.0) + diffDegrees * (screenWidth / fovDegrees);
}

/// Returns true when the angular offset falls within the reticle hit zone.
bool isAngleHit(
  double diffDegrees, {
  double thresholdDegrees = hitAngleThresholdDegrees,
}) {
  return diffDegrees.abs() < thresholdDegrees;
}

/// Updates player heading from portrait `gyro.y` angular velocity (rad/s).
double applyGyroDelta(
  double currentAngle,
  double gyroYRadPerSec,
  double dtSeconds,
) {
  final double updated =
      currentAngle - gyroYRadPerSec * dtSeconds * (180.0 / math.pi);
  return wrapAngleDegrees(updated);
}

/// Updates player heading from a horizontal drag delta in logical pixels.
///
/// Dragging left turns the camera aim right, matching natural AR panning.
double applyDragDelta(
  double currentAngle,
  double dragDeltaPixels,
  double screenWidth, {
  double fovDegrees = cameraFovDegrees,
}) {
  if (screenWidth <= 0) return currentAngle;
  final double deltaDegrees = dragDeltaPixels * (fovDegrees / screenWidth);
  return wrapAngleDegrees(currentAngle - deltaDegrees);
}

/// Manages gyroscope aiming with automatic and manual drag-to-aim fallback.
class AimService {
  AimService({
    Stream<GyroscopeEvent>? gyroscopeStream,
  }) : _gyroscopeStream = gyroscopeStream;

  final Stream<GyroscopeEvent>? _gyroscopeStream;

  final ValueNotifier<AimMode> modeNotifier =
      ValueNotifier<AimMode>(AimMode.gyro);

  StreamSubscription<GyroscopeEvent>? _subscription;
  Timer? _sensorWatchdog;

  double _myAngle = 0.0;
  double _dragOffset = 0.0;
  double _latestGyroY = 0.0;
  bool _hasGyroSample = false;
  bool _manualDragForced = false;
  bool _gyroUnavailable = false;
  bool _paused = false;
  bool _disposed = false;

  /// Current player heading in degrees (`[-180, 180)`).
  double get myAngle => _myAngle;

  /// Accumulated drag offset in degrees, reset by [recenter].
  double get dragOffset => _dragOffset;

  /// Active control mode (`GYRO` or `DRAG`).
  AimMode get mode => modeNotifier.value;

  /// Starts listening to the gyroscope at `SensorInterval.gameInterval`.
  void start() {
    if (_disposed || _paused || _gyroUnavailable) return;
    _cancelSubscription();

    final Stream<GyroscopeEvent> stream = _gyroscopeStream ??
        gyroscopeEventStream(samplingPeriod: SensorInterval.gameInterval);

    try {
      _subscription = stream.listen(
        (GyroscopeEvent event) {
          _hasGyroSample = true;
          _sensorWatchdog?.cancel();
          _sensorWatchdog = null;
          _latestGyroY = event.y.isFinite ? event.y : 0.0;
          if (!_manualDragForced && modeNotifier.value != AimMode.gyro) {
            modeNotifier.value = AimMode.gyro;
          }
        },
        onError: (Object _) {
          _fallbackToDrag(permanent: true);
        },
        cancelOnError: true,
      );

      // Some budget phones omit gyro events without emitting a stream error.
      if (!_hasGyroSample) {
        _sensorWatchdog = Timer(const Duration(seconds: 2), () {
          if (!_hasGyroSample && !_disposed && !_paused) {
            _fallbackToDrag(permanent: false);
          }
        });
      }
    } catch (_) {
      _fallbackToDrag(permanent: true);
    }
  }

  void _fallbackToDrag({required bool permanent}) {
    if (permanent) {
      _gyroUnavailable = true;
      _cancelSubscription();
    }
    _latestGyroY = 0.0;
    if (!_disposed && modeNotifier.value != AimMode.drag) {
      modeNotifier.value = AimMode.drag;
    }
  }

  /// Advances heading from the latest gyroscope sample using the game loop dt.
  void update(double dt) {
    if (_paused || _disposed || modeNotifier.value != AimMode.gyro) return;
    // Ignore tiny resting drift to keep the reticle steady on cheap sensors.
    if (_latestGyroY.abs() < 0.015) return;
    _myAngle = applyGyroDelta(_myAngle, _latestGyroY, dt);
  }

  /// Applies horizontal drag movement (always works even when gyro is active).
  void addDragDelta(double dragDeltaPixels, double screenWidth) {
    if (_paused || _disposed || screenWidth <= 0) return;
    final double prev = _myAngle;
    _myAngle = applyDragDelta(_myAngle, dragDeltaPixels, screenWidth);
    _dragOffset = wrapAngleDegrees(_dragOffset + (_myAngle - prev));
  }

  /// Resets aim heading and accumulated drag offset to zero.
  void recenter() {
    _myAngle = 0.0;
    _dragOffset = 0.0;
    _latestGyroY = 0.0;
  }

  /// Allows players or judges to manually toggle between GYRO and DRAG mode.
  void toggleMode() {
    if (_disposed) return;
    if (modeNotifier.value == AimMode.gyro) {
      _manualDragForced = true;
      _latestGyroY = 0.0;
      modeNotifier.value = AimMode.drag;
    } else if (!_gyroUnavailable) {
      _manualDragForced = false;
      modeNotifier.value = AimMode.gyro;
      if (_subscription == null && !_paused) {
        start();
      }
    }
  }

  /// Stops gyroscope sampling when the app backgrounds.
  void pause() {
    _paused = true;
    _latestGyroY = 0.0;
    _cancelSubscription();
  }

  /// Resumes gyroscope sampling when the app returns to foreground.
  void resume() {
    if (_disposed) return;
    _paused = false;
    if (!_gyroUnavailable && !_manualDragForced) {
      start();
    }
  }

  void _cancelSubscription() {
    _sensorWatchdog?.cancel();
    _sensorWatchdog = null;
    _subscription?.cancel();
    _subscription = null;
  }

  /// Cleans up stream subscriptions and notifiers.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _cancelSubscription();
    modeNotifier.dispose();
  }
}
