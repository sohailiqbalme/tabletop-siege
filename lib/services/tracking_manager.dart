import 'package:flutter/foundation.dart';

/// Explicit tracking health states defined in the LightWars Lite plan.
enum TrackingState {
  tracking,
  degraded,
  lost,
  recovering;

  String get label => switch (this) {
        TrackingState.tracking => 'TRACKING',
        TrackingState.degraded => 'DEGRADED',
        TrackingState.lost => 'LOST',
        TrackingState.recovering => 'RECOVERING',
      };

  String get guidance => switch (this) {
        TrackingState.tracking => 'Lock steady',
        TrackingState.degraded => 'Low confidence • Aim carefully',
        TrackingState.lost => 'Tracking lost • Tap Recenter',
        TrackingState.recovering => 'Reacquiring reference…',
      };

  bool get allowsInteraction =>
      this == TrackingState.tracking || this == TrackingState.degraded;
}

/// Pure-Dart state machine for sensor/marker tracking stability & recovery.
class TrackingManager {
  final ValueNotifier<TrackingState> stateNotifier =
      ValueNotifier<TrackingState>(TrackingState.tracking);

  double _confidence = 1.0;
  double _lostSeconds = 0.0;

  TrackingState get state => stateNotifier.value;
  double get confidence => _confidence;

  /// Records a valid visual/sensor update with normalized confidence `[0, 1]`.
  void onReferenceSeen(double confidence) {
    _confidence = confidence.clamp(0.0, 1.0);
    _lostSeconds = 0.0;
    if (_confidence >= 0.65) {
      stateNotifier.value = TrackingState.tracking;
    } else if (_confidence >= 0.30) {
      stateNotifier.value = TrackingState.degraded;
    } else if (stateNotifier.value == TrackingState.lost) {
      stateNotifier.value = TrackingState.recovering;
    } else {
      stateNotifier.value = TrackingState.degraded;
    }
  }

  /// Records a frame with no valid visual marker / stale sensor feed.
  void onReferenceMissing(double dtSeconds) {
    _lostSeconds += dtSeconds < 0 ? 0 : dtSeconds;
    _confidence = (_confidence - dtSeconds * 0.45).clamp(0.0, 1.0);
    if (_lostSeconds >= 2.0) {
      stateNotifier.value = TrackingState.lost;
    } else if (_lostSeconds >= 0.6) {
      stateNotifier.value = TrackingState.degraded;
    }
  }

  /// Starts recovery after a manual recenter or returning from pause.
  void beginRecovery() {
    _lostSeconds = 0.0;
    stateNotifier.value = TrackingState.recovering;
  }

  /// Resets to healthy tracking state (e.g., on Touch mode / recenter).
  void reset() {
    _confidence = 1.0;
    _lostSeconds = 0.0;
    stateNotifier.value = TrackingState.tracking;
  }

  void dispose() {
    stateNotifier.dispose();
  }
}
