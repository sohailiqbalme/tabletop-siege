import 'dart:math' as math;

import 'heading_targeting.dart';

/// v8 person-gated duel hits.
///
/// A shot may damage an opponent only when the camera actually sees a
/// person at the crosshair (ML Kit pose detection, or the opponent's
/// registered marker tag) AND the calibrated heading says that direction
/// is the opponent. Firing at walls, floor, furniture or random objects
/// is a MISS with feedback — the v7 heading-cone/fallback alone was too
/// permissive and damaged the opponent from anywhere.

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
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  /// Head landmark centre (nose/eyes), -1 when unknown.
  final double headX;
  final double headY;
  final double confidence;

  double get centerX => (left + right) / 2;
  double get centerY => (top + bottom) / 2;
  double get width => math.max(0.0, right - left);
  double get height => math.max(0.0, bottom - top);

  bool get isValid => width > 0.03 && height > 0.05;

  /// Generous: crosshair inside the box expanded by [margin], or close
  /// to the person centre (partial body at frame edge still counts).
  bool containsCrosshair({double margin = 0.09}) {
    if (!isValid) return false;
    if (0.5 >= left - margin &&
        0.5 <= right + margin &&
        0.5 >= top - margin &&
        0.5 <= bottom + margin) {
      return true;
    }
    final dx = centerX - 0.5;
    final dy = centerY - 0.5;
    return math.sqrt(dx * dx + dy * dy) <= 0.30;
  }

  /// Crosshair on the head: near the head landmark, or in the top
  /// quarter of the person box.
  bool get crosshairOnHead {
    if (headX >= 0 && headY >= 0) {
      final dx = headX - 0.5;
      final dy = headY - 0.5;
      if (math.sqrt(dx * dx + dy * dy) <= 0.14) return true;
    }
    return 0.5 <= top + height * 0.28 && containsCrosshair();
  }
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
/// Uncalibrated centred-aim (fallbackHit) still requires a person at the
/// crosshair — calibration identifies *which* person, detection proves
/// there *is* a person.
PersonGateResult evaluatePersonGate({
  required List<PersonBox> persons,
  required HeadingShotResult heading,
  bool markerLock = false,
}) {
  if (markerLock) return const PersonGateResult(PersonGateOutcome.markerHit);

  PersonBox? best;
  var bestDist = double.infinity;
  for (final p in persons) {
    if (!p.containsCrosshair()) continue;
    final dx = p.centerX - 0.5;
    final dy = p.centerY - 0.5;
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
    best.crosshairOnHead
        ? PersonGateOutcome.headshot
        : PersonGateOutcome.hit,
    person: best,
  );
}
