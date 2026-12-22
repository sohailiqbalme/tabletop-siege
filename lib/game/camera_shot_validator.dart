import 'dart:math' as math;
import 'dart:ui';

import '../services/marker_tracker.dart';
import '../services/native_vision_service.dart';
import '../services/registration.dart';
import '../services/tracking_manager.dart';
import 'cover.dart';
import 'duel.dart';
import 'heading_targeting.dart';
import 'model_geometry.dart';
import 'person_gate.dart';

/// Explicit outcome of a camera-based shot attempt.
///
/// Only [confirmedHit] may reduce an opponent's health or award score/kills.
enum CameraShotOutcome {
  /// Shot visibly intersected a valid registered opponent with clear LOS.
  confirmedHit,

  /// Crosshair pointed at empty air, background, or outside every valid hitbox.
  noTarget,

  /// Crosshair intersected a person who is NOT the registered opponent.
  unrelatedPerson,

  /// Crosshair intersected self or a teammate marker in team mode.
  friendlyTarget,

  /// Crosshair intersected an unknown, expired, or disconnected marker.
  unregisteredTarget,

  /// Person detected under crosshair, but calibrated heading points elsewhere.
  notOpponent,

  /// A closer registered cover marker or Level 2 barrier blocked the shot ray.
  occludedByCover,

  /// Frame/tracking data is stale, lost, or below confidence requirements.
  staleTracking,
}

/// Complete, auditable result from [CameraShotValidator.evaluate].
class CameraShotResult {
  const CameraShotResult({
    required this.outcome,
    this.targetId,
    this.headshot = false,
    this.distanceMeters,
    this.blockerId,
    this.markerLock = false,
    this.matchedPerson,
    this.matchedMarker,
    this.reason = '',
  });

  final CameraShotOutcome outcome;
  final int? targetId;
  final bool headshot;
  final double? distanceMeters;
  final int? blockerId;
  final bool markerLock;
  final PersonBox? matchedPerson;
  final DetectedMarker? matchedMarker;
  final String reason;

  bool get isHit => outcome == CameraShotOutcome.confirmedHit;
}

/// Computes the exact upright preview aspect ratio for a [VisionFrame].
double frameDisplayAspect(VisionFrame frame) {
  final rot = frame.rotationDeg % 360;
  final w = (rot == 90 || rot == 270) ? frame.frameHeight : frame.frameWidth;
  final h = (rot == 90 || rot == 270) ? frame.frameWidth : frame.frameHeight;
  return (w / math.max(1, h)).clamp(0.4, 2.5);
}

/// Computes the exact centered `BoxFit.contain` display rect for camera preview.
///
/// Using this same rect for `Texture`, overlay drawing, and crosshair mapping
/// prevents misalignment on phones whose screen aspect differs from the camera.
Rect fitCameraPreviewRect(Size containerSize, double frameAspect) {
  if (containerSize.width <= 0 ||
      containerSize.height <= 0 ||
      !frameAspect.isFinite ||
      frameAspect <= 0) {
    return Offset.zero & containerSize;
  }
  final containerAspect = containerSize.width / containerSize.height;
  if (containerAspect > frameAspect) {
    final h = containerSize.height;
    final w = h * frameAspect;
    return Rect.fromLTWH((containerSize.width - w) * 0.5, 0, w, h);
  } else {
    final w = containerSize.width;
    final h = w / frameAspect;
    return Rect.fromLTWH(0, (containerSize.height - h) * 0.5, w, h);
  }
}

/// Distance from point ([px], [py]) to line segment ([x1], [y1])–([x2], [y2]).
double pointToSegmentDistance(
  double px,
  double py,
  double x1,
  double y1,
  double x2,
  double y2,
) {
  final dx = x2 - x1;
  final dy = y2 - y1;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    return math.sqrt((px - x1) * (px - x1) + (py - y1) * (py - y1));
  }
  final t = (((px - x1) * dx + (py - y1) * dy) / lenSq).clamp(0.0, 1.0);
  final cx = x1 + t * dx;
  final cy = y1 + t * dy;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}

/// Exact point-in-polygon check (ray casting) with small edge jitter tolerance.
///
/// Works for both clockwise and counter-clockwise quads under any camera rotation.
bool pointInQuad(
  double px,
  double py,
  List<(double, double)> quad, {
  double padding = 0.01,
}) {
  if (quad.length < 3 || !px.isFinite || !py.isFinite) return false;
  var inside = false;
  for (int i = 0, j = quad.length - 1; i < quad.length; j = i++) {
    final (xi, yi) = quad[i];
    final (xj, yj) = quad[j];
    if (!xi.isFinite || !yi.isFinite || !xj.isFinite || !yj.isFinite) {
      return false;
    }
    final intersects = ((yi > py) != (yj > py)) &&
        (px < (xj - xi) * (py - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) + xi);
    if (intersects) inside = !inside;
  }
  if (inside) return true;
  if (padding <= 0) return false;
  for (int i = 0; i < quad.length; i++) {
    final (x1, y1) = quad[i];
    final (x2, y2) = quad[(i + 1) % quad.length];
    if (pointToSegmentDistance(px, py, x1, y1, x2, y2) <= padding) {
      return true;
    }
  }
  return false;
}

/// Returns the display-normalized 4 corners of [marker] rotated by [rotationDeg].
List<(double, double)> markerDisplayQuad(DetectedMarker marker, int rotationDeg) {
  if (marker.corners.length != 8) return const <(double, double)>[];
  return <(double, double)>[
    for (int i = 0; i < 8; i += 2)
      transformNormalizedPoint(
          marker.corners[i], marker.corners[i + 1], rotationDeg),
  ];
}

/// Pure, deterministic camera-based shooting validator shared by all AR screens.
///
/// Guarantees:
/// 1. Only fresh, high-confidence detections can register hits.
/// 2. Aim ray/crosshair must strictly intersect a marker quad OR a verified
///    body silhouette (anatomical capsules / tight body box).
/// 3. Unregistered tags, background objects, empty air, teammates, self, and
///    unrelated bystanders NEVER take or trigger damage.
/// 4. Closer registered cover markers OR Level 2 cover obstacles block shots.
class CameraShotValidator {
  const CameraShotValidator._();

  static const int defaultMaxFrameAgeMs = 450;
  static const int defaultMaxPersonAgeMs = 250;
  static const double defaultMinConfidence = 0.30;
  static const double defaultQuadPadding = 0.012;
  static const double defaultBodyMargin = 0.01;
  static const double _maxCenterFallbackRadius = 0.04;

  static CameraShotResult evaluate({
    required VisionFrame frame,
    required MarkerTracker tracker,
    int? nowMs,
    int? frameAgeMs,
    double aimX = 0.5,
    double aimY = 0.5,
    TrackingState? trackingState,
    RegistrationRegistry? registry,
    DuelMatch? duel,
    int? shooterId,
    int? shooterTeam,
    List<CoverObstacle> arenaObstacles = const <CoverObstacle>[],
    List<PersonBox>? personsOverride,
    int? personsAgeMs,
    HeadingShotResult? heading,
    bool allowTaglessPerson = false,
    int? fallbackTargetId,
    double aimYawDeg = 0.0,
    double aimPitchDeg = 0.0,
    int maxFrameAgeMs = defaultMaxFrameAgeMs,
    int maxPersonAgeMs = defaultMaxPersonAgeMs,
    double minConfidence = defaultMinConfidence,
    double quadPadding = defaultQuadPadding,
    double bodyMargin = defaultBodyMargin,
  }) {
    // 1. Freshness & tracking state checks.
    if (trackingState != null && !trackingState.allowsInteraction) {
      return const CameraShotResult(
        outcome: CameraShotOutcome.staleTracking,
        reason: 'Tracking lost — hold steady on target.',
      );
    }
    if (frameAgeMs != null && frameAgeMs > maxFrameAgeMs) {
      return const CameraShotResult(
        outcome: CameraShotOutcome.staleTracking,
        reason: 'Tracking stale — waiting for fresh camera frame.',
      );
    }
    if (frameAgeMs == null &&
        nowMs != null &&
        frame.timestampMs > 0 &&
        nowMs - frame.timestampMs > maxFrameAgeMs) {
      return const CameraShotResult(
        outcome: CameraShotOutcome.staleTracking,
        reason: 'Tracking stale — waiting for fresh camera frame.',
      );
    }

    final personsFresh = personsAgeMs == null || personsAgeMs <= maxPersonAgeMs;
    final activePersons = personsFresh
        ? (personsOverride ?? frame.persons)
            .where((p) => p.isValid)
            .toList(growable: false)
        : const <PersonBox>[];

    // Precompute marker quads & classify visible tags.
    final enemyMarkers = <({DetectedMarker det, List<(double, double)> quad, (double, double) center})>[];
    final coverMarkers = <({DetectedMarker det, List<(double, double)> quad, (double, double) center})>[];
    final friendlyMarkers = <({DetectedMarker det, List<(double, double)> quad, (double, double) center})>[];
    final unknownMarkers = <({DetectedMarker det, List<(double, double)> quad, (double, double) center})>[];

    final hasRegistryEntries = registry != null && registry.all.isNotEmpty;
    final resolveMs = nowMs ?? frame.timestampMs;

    for (final det in frame.markers) {
      if (det.confidence < minConfidence) continue;
      if (det.distMeters.isNaN || !det.distMeters.isFinite || det.distMeters < 0) {
        continue;
      }
      final quad = markerDisplayQuad(det, frame.rotationDeg);
      final center = transformNormalizedPoint(det.cx, det.cy, frame.rotationDeg);

      final regMarker = tracker.activeTarget(det.id);
      if (regMarker == null || !det.registered) {
        unknownMarkers.add((det: det, quad: quad, center: center));
        continue;
      }

      if (regMarker.role == MarkerRole.cover) {
        coverMarkers.add((det: det, quad: quad, center: center));
        continue;
      }

      if (regMarker.role != MarkerRole.player) {
        // Anchor tags or non-player markers are never shootable targets.
        continue;
      }

      // Enforce RegistrationRegistry ownership/connection/expiry when active.
      SquadTeam? regTeam;
      int? ownerId = regMarker.ownerPlayerId;
      if (hasRegistryEntries) {
        final regPlayer = registry.resolveMarker(det.id, resolveMs);
        if (regPlayer == null || !regPlayer.connected) {
          unknownMarkers.add((det: det, quad: quad, center: center));
          continue;
        }
        ownerId = regPlayer.playerId;
        regTeam = regPlayer.team;
      }

      // Check DuelMatch state & team allegiance when in a multiplayer duel.
      final duelPlayer = duel?.player(ownerId ?? det.id);
      if (duel != null && (duelPlayer == null || !duelPlayer.alive)) {
        continue;
      }

      final isSelf = shooterId != null &&
          ((ownerId != null && ownerId == shooterId) || det.id == shooterId);
      final isSameTeam = _isSameTeam(
        duel: duel,
        shooterTeam: shooterTeam,
        targetDuelTeam: duelPlayer?.team,
        targetRegTeam: regTeam,
      );
      if (isSelf || isSameTeam) {
        friendlyMarkers.add((det: det, quad: quad, center: center));
        continue;
      }

      enemyMarkers.add((det: det, quad: quad, center: center));
    }

    // Helper: checks if the crosshair hits a marker's quad (or tiny fallback center
    // ONLY when corners are absent — never a large proximity circle).
    bool hitsMarker(
      DetectedMarker det,
      List<(double, double)> quad,
      (double, double) center,
    ) {
      if (quad.length == 4) {
        return pointInQuad(aimX, aimY, quad, padding: quadPadding);
      }
      final dx = center.$1 - aimX;
      final dy = center.$2 - aimY;
      return math.sqrt(dx * dx + dy * dy) <= _maxCenterFallbackRadius;
    }

    // Helper: checks closer Level 1 cover tag OR Level 2 arena obstacle blocking aim.
    int? findBlockingCoverId(double targetDist) {
      if (targetDist <= 0) return null;
      for (final c in coverMarkers) {
        if (c.det.distMeters <= 0 || c.det.distMeters >= targetDist) continue;
        if (hitsMarker(c.det, c.quad, c.center)) {
          return c.det.id;
        }
      }
      if (arenaObstacles.isNotEmpty) {
        final ray = centerRay(aimYawDeg, aimPitchDeg);
        for (final obs in arenaObstacles) {
          final hitDist = intersectCuboid(ray, obs.collider);
          if (hitDist != null && hitDist < targetDist) {
            return obs.id;
          }
        }
      }
      return null;
    }

    // 2. Check direct hit on a valid registered enemy marker OR a detected
    //    person whose body contains that registered enemy marker.
    DetectedMarker? hitEnemy;
    PersonBox? hitEnemyPerson;
    double bestDist = double.infinity;

    for (final e in enemyMarkers) {
      final directQuadHit = hitsMarker(e.det, e.quad, e.center);
      PersonBox? owningPerson;
      for (final p in activePersons) {
        // Associate person with enemy marker only if the marker center sits
        // inside (or tightly on the chest of) that person's bounding box.
        if (e.center.$1 >= p.left - 0.04 &&
            e.center.$1 <= p.right + 0.04 &&
            e.center.$2 >= p.top - 0.04 &&
            e.center.$2 <= p.bottom + 0.04) {
          owningPerson = p;
          break;
        }
      }
      final bodyHit =
          owningPerson != null && owningPerson.containsPoint(aimX, aimY, margin: bodyMargin);
      if (!directQuadHit && !bodyHit) continue;

      final dist = e.det.distMeters > 0 ? e.det.distMeters : 999.0;
      if (dist < bestDist) {
        bestDist = dist;
        hitEnemy = e.det;
        hitEnemyPerson = owningPerson;
      }
    }

    if (hitEnemy != null) {
      final targetDist = hitEnemy.distMeters > 0 ? hitEnemy.distMeters : 0.0;
      final blocker = findBlockingCoverId(targetDist);
      if (blocker != null) {
        return CameraShotResult(
          outcome: CameraShotOutcome.occludedByCover,
          targetId: hitEnemy.id,
          blockerId: blocker,
          distanceMeters: targetDist > 0 ? targetDist : null,
          matchedMarker: hitEnemy,
          matchedPerson: hitEnemyPerson,
          reason: 'Blocked by cover in front of #${hitEnemy.id}.',
        );
      }

      // Accurate headshot: ONLY when a real detected body confirms the head
      // landmark/top region at the crosshair (never empty air above a marker).
      final isHead = hitEnemyPerson != null &&
          hitEnemyPerson.isPointOnHead(aimX, aimY, margin: bodyMargin);

      return CameraShotResult(
        outcome: CameraShotOutcome.confirmedHit,
        targetId: hitEnemy.id,
        headshot: isHead,
        distanceMeters: hitEnemy.distMeters > 0 ? hitEnemy.distMeters : null,
        markerLock: true,
        matchedMarker: hitEnemy,
        matchedPerson: hitEnemyPerson,
        reason: isHead
            ? 'Confirmed headshot on #${hitEnemy.id}.'
            : 'Confirmed hit on #${hitEnemy.id}.',
      );
    }

    // 3. Reject shots aimed at self/teammate markers.
    for (final f in friendlyMarkers) {
      if (hitsMarker(f.det, f.quad, f.center)) {
        return CameraShotResult(
          outcome: CameraShotOutcome.friendlyTarget,
          targetId: f.det.id,
          matchedMarker: f.det,
          reason: 'Friendly target — hold fire.',
        );
      }
    }

    // 4. Reject shots aimed at unregistered / expired / disconnected markers.
    for (final u in unknownMarkers) {
      if (hitsMarker(u.det, u.quad, u.center)) {
        return CameraShotResult(
          outcome: CameraShotOutcome.unregisteredTarget,
          targetId: u.det.id,
          matchedMarker: u.det,
          reason: 'Unregistered marker ignored.',
        );
      }
    }

    // 5. Check whether the crosshair hits a person silhouette.
    PersonBox? personAtAim;
    double bestPersonDist = double.infinity;
    for (final p in activePersons) {
      if (!p.containsPoint(aimX, aimY, margin: bodyMargin)) continue;
      final dx = p.centerX - aimX;
      final dy = p.centerY - aimY;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < bestPersonDist) {
        bestPersonDist = d;
        personAtAim = p;
      }
    }

    if (personAtAim != null) {
      // If a registered enemy marker IS visible elsewhere in the frame (not on
      // this person), this person at the crosshair is an unrelated bystander.
      if (enemyMarkers.isNotEmpty) {
        return CameraShotResult(
          outcome: CameraShotOutcome.unrelatedPerson,
          matchedPerson: personAtAim,
          reason: 'Unrelated person — aim at your opponent.',
        );
      }

      // If a friendly marker sits on this person, never treat them as an enemy.
      for (final f in friendlyMarkers) {
        if (f.center.$1 >= personAtAim.left - 0.04 &&
            f.center.$1 <= personAtAim.right + 0.04 &&
            f.center.$2 >= personAtAim.top - 0.04 &&
            f.center.$2 <= personAtAim.bottom + 0.04) {
          return CameraShotResult(
            outcome: CameraShotOutcome.friendlyTarget,
            targetId: f.det.id,
            matchedPerson: personAtAim,
            matchedMarker: f.det,
            reason: 'Friendly player — hold fire.',
          );
        }
      }

      // Tagless person-gated duel mode (when enabled by caller).
      if (!allowTaglessPerson) {
        return CameraShotResult(
          outcome: CameraShotOutcome.unrelatedPerson,
          matchedPerson: personAtAim,
          reason: 'Person has no registered opponent marker.',
        );
      }

      // Require calibrated heading agreement when available.
      if (heading != null && heading.outcome == HeadingShotOutcome.coneMiss) {
        return CameraShotResult(
          outcome: CameraShotOutcome.notOpponent,
          targetId: fallbackTargetId,
          matchedPerson: personAtAim,
          reason: 'Person seen, but heading points away from opponent.',
        );
      }

      // Check Level 2 cover obstacles & closer cover tags along the crosshair.
      final blocker = findBlockingCoverId(9.0);
      if (blocker != null) {
        return CameraShotResult(
          outcome: CameraShotOutcome.occludedByCover,
          targetId: fallbackTargetId,
          blockerId: blocker,
          matchedPerson: personAtAim,
          reason: 'Blocked by cover barrier.',
        );
      }

      if (fallbackTargetId == null) {
        return const CameraShotResult(
          outcome: CameraShotOutcome.noTarget,
          reason: 'No alive opponent.',
        );
      }

      final isHead =
          personAtAim.isPointOnHead(aimX, aimY, margin: bodyMargin);
      return CameraShotResult(
        outcome: CameraShotOutcome.confirmedHit,
        targetId: fallbackTargetId,
        headshot: isHead,
        matchedPerson: personAtAim,
        reason: isHead ? 'Confirmed headshot.' : 'Confirmed body hit.',
      );
    }

    // 6. Empty air, background object, or off-body miss.
    if (enemyMarkers.isNotEmpty) {
      return const CameraShotResult(
        outcome: CameraShotOutcome.noTarget,
        reason: 'Missed — aim directly at the opponent.',
      );
    }

    return const CameraShotResult(
      outcome: CameraShotOutcome.noTarget,
      reason: 'No valid target in crosshair.',
    );
  }

  static bool _isSameTeam({
    required DuelMatch? duel,
    required int? shooterTeam,
    required int? targetDuelTeam,
    required SquadTeam? targetRegTeam,
  }) {
    if (shooterTeam == null || shooterTeam < 0) return false;
    if (duel != null) {
      if (!duel.teamMode) return false;
      return targetDuelTeam != null &&
          targetDuelTeam >= 0 &&
          targetDuelTeam == shooterTeam;
    }
    if (targetRegTeam != null) {
      final regIdx = targetRegTeam == SquadTeam.alpha ? 0 : 1;
      return regIdx == shooterTeam;
    }
    return false;
  }
}
