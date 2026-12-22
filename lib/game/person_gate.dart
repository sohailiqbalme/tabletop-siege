import 'dart:math' as math;

import 'heading_targeting.dart';

/// v8/v10 person-gated duel hits.
///
/// A shot may damage an opponent only when the camera actually sees a
/// valid body at the crosshair (ML Kit pose detection, or the opponent's
/// registered marker tag) AND the calibrated heading says that direction
/// is the opponent. Firing at walls, floor, furniture, unrelated people,
/// or empty air around a body is a MISS with feedback.

/// One anatomical body segment capsule in normalized display coordinates (0..1).
///
/// Used so empty space inside a person's axis-aligned bounding box (for
/// example under an outstretched arm or between the legs) never counts as
/// a hit.
class BodySegment {
  const BodySegment({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    required this.radius,
  });

  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final double radius;

  /// True when normalized point ([px], [py]) lies inside this capsule.
  bool containsPoint(double px, double py, {double extraRadius = 0.0}) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final lenSq = dx * dx + dy * dy;
    final r = math.max(0.0, radius + extraRadius);
    if (lenSq <= 1e-9) {
      final rx = px - x1;
      final ry = py - y1;
      return rx * rx + ry * ry <= r * r;
    }
    final t = (((px - x1) * dx + (py - y1) * dy) / lenSq).clamp(0.0, 1.0);
    final cx = x1 + t * dx;
    final cy = y1 + t * dy;
    final rx = px - cx;
    final ry = py - cy;
    return rx * rx + ry * ry <= r * r;
  }
}

/// One detected person, normalized display coordinates (0..1).
class PersonBox {
  const PersonBox({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.headX = -1,
    this.headY = -1,
    this.confidence = 0,
    this.segments = const <BodySegment>[],
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  /// Head landmark centre (nose/eyes), -1 when unknown.
  final double headX;
  final double headY;
  final double confidence;

  /// Optional anatomical capsule segments (torso, head, limbs) for exact
  /// body-silhouette hit testing instead of a loose AABB rectangle.
  final List<BodySegment> segments;

  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
  double get width => math.max(0.0, right - left);
  double get height => math.max(0.0, bottom - top);

  bool get isValid =>
      width > 0.03 &&
      height > 0.05 &&
      left.isFinite &&
      top.isFinite &&
      right.isFinite &&
      bottom.isFinite;

  /// True when normalized point ([px], [py]) genuinely intersects this person's
  /// body (anatomical capsules when available, otherwise tight bounding box).
  ///
  /// No loose 30%-screen circle fallback is used — empty air and background
  /// objects near a player always miss.
  bool containsPoint(double px, double py, {double margin = 0.01}) {
    if (!isValid || !px.isFinite || !py.isFinite) return false;
    final safeMargin = margin.clamp(0.0, 0.03);
    if (segments.isNotEmpty) {
      for (final seg in segments) {
        if (seg.containsPoint(px, py, extraRadius: safeMargin)) {
          return true;
        }
      }
      return false;
    }
    return px >= left - safeMargin &&
        px <= right + safeMargin &&
        py >= top - safeMargin &&
        py <= bottom + safeMargin;
  }

  /// True when the screen crosshair `(0.5, 0.5)` intersects this body.
  bool containsCrosshair({double margin = 0.01}) =>
      containsPoint(0.5, 0.5, margin: margin);

  /// True when normalized point ([px], [py]) lies inside this person's head.
  bool isPointOnHead(double px, double py, {double margin = 0.01}) {
    if (!containsPoint(px, py, margin: margin)) return false;
    if (headX >= 0 && headY >= 0 && headX.isFinite && headY.isFinite) {
      // Scale head radius proportionally to body height (human head ~13% height),
      // clamped so distant players stay crisp and close players stay fair.
      final headRadius = (height * 0.14).clamp(0.035, 0.085) + margin;
      final dx = px - headX;
      final dy = py - headY;
      if (dx * dx + dy * dy <= headRadius * headRadius) return true;
    }
    return py >= top - margin && py <= top + height * 0.26;
  }

  /// Crosshair on the head: must intersect the actual body AND sit on the
  /// head landmark circle or top quarter of the body (never empty air above).
  bool get crosshairOnHead => isPointOnHead(0.5, 0.5);
}

enum PersonGateOutcome {
  /// Person at crosshair + heading agrees: body hit.
  hit,

  /// Person at crosshair, crosshair on head + heading agrees.
  headshot,

  /// Opponent marker tag at crosshair (tag proves the player).
  markerHit,

  /// No person (and no opponent tag) at crosshair: random object/wall.
  noTarget,

  /// A person is visible but heading says that is not the opponent.
  notOpponent,
}

class PersonGateResult {
  const PersonGateResult(this.outcome, {this.person});
  final PersonGateOutcome outcome;
  final PersonBox? person;

  bool get isHit =>
      outcome == PersonGateOutcome.hit ||
      outcome == PersonGateOutcome.headshot ||
      outcome == PersonGateOutcome.markerHit;
  bool get isHeadshot => outcome == PersonGateOutcome.headshot;
}

/// Pure hit-gating shared by arena UI and tests.
///
/// [heading] is the calibrated heading verdict for the chosen opponent.
/// Uncalibrated centred-aim (fallbackHit) still requires a person strictly
/// intersecting the crosshair — calibration identifies *which* person,
/// detection proves there *is* a person right under the reticle.
PersonGateResult evaluatePersonGate({
  required List<PersonBox> persons,
  required HeadingShotResult heading,
  bool markerLock = false,
  double aimX = 0.5,
  double aimY = 0.5,
}) {
  if (markerLock) return const PersonGateResult(PersonGateOutcome.markerHit);

  PersonBox? best;
  var bestDist = double.infinity;
  for (final p in persons) {
    if (!p.containsPoint(aimX, aimY)) continue;
    final dx = p.centerX - aimX;
    final dy = p.centerY - aimY;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < bestDist) {
      bestDist = dist;
      best = p;
    }
  }
  if (best == null) {
    return const PersonGateResult(PersonGateOutcome.noTarget);
  }
  if (heading.outcome == HeadingShotOutcome.coneMiss) {
    return PersonGateResult(PersonGateOutcome.notOpponent, person: best);
  }
  return PersonGateResult(
    best.isPointOnHead(aimX, aimY)
        ? PersonGateOutcome.headshot
        : PersonGateOutcome.hit,
    person: best,
  );
}
