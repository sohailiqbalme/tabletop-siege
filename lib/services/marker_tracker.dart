/// Role assigned to a registered session-linked visual marker (e.g. AprilTag).
enum MarkerRole {
  player,
  cover,
  anchor,
}

/// Registered physical marker metadata (ready for native AprilTag JNI backend).
class VisualMarker {
  VisualMarker({
    required this.id,
    required this.role,
    required this.label,
    this.ownerPlayerId,
  });

  final int id;
  final MarkerRole role;
  final String label;
  final int? ownerPlayerId;

  double confidence = 0.0;
  double yawDegrees = 0.0;
  double pitchDegrees = 0.0;
  double distanceMeters = 0.0;
  int lastSeenMs = -1;

  bool get isVisible => confidence >= 0.30;
}

/// Session-linked marker registry preventing unknown markers from affecting play.
///
/// NOTE: This pure-Dart interface is the seam for a future native AprilTag/OpenCV
/// JNI detector so gameplay and networking remain unchanged when native CV lands.
class MarkerTracker {
  final Map<int, VisualMarker> _registered = <int, VisualMarker>{};

  Iterable<VisualMarker> get markers => _registered.values;

  void register(VisualMarker marker) {
    _registered[marker.id] = marker;
  }

  void clear() {
    _registered.clear();
  }

  /// Ingests a marker observation; returns `false` if marker ID is unregistered.
  bool observe({
    required int id,
    required double confidence,
    required double yawDegrees,
    required double pitchDegrees,
    required double distanceMeters,
    required int nowMs,
  }) {
    final marker = _registered[id];
    if (marker == null) return false;
    marker
      ..confidence = confidence.clamp(0.0, 1.0)
      ..yawDegrees = yawDegrees
      ..pitchDegrees = pitchDegrees
      ..distanceMeters = distanceMeters < 0 ? 0 : distanceMeters
      ..lastSeenMs = nowMs;
    return true;
  }

  /// Suspends visibility for markers obscured longer than [timeoutMs].
  void expireStale(int nowMs, {int timeoutMs = 450}) {
    for (final marker in _registered.values) {
      if (marker.lastSeenMs >= 0 && nowMs - marker.lastSeenMs > timeoutMs) {
        marker.confidence = 0.0;
      }
    }
  }

  /// Returns active player marker matching [id], or `null` if unknown/obscured.
  VisualMarker? activeTarget(int id) {
    final marker = _registered[id];
    if (marker == null || !marker.isVisible) return null;
    return marker;
  }
}
