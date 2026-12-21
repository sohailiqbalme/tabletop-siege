import 'dart:math' as math;

import 'aim_math.dart';

/// Light Wars-style heading targeting (v6).
///
/// At duel start each player faces their opponent / the arena centre and
/// taps CALIBRATE: that direction becomes heading 0 for them. From then on
/// the gyro/drag aim heading says where they are pointing relative to that
/// reference. A shot hits when the aim heading is within a generous cone
/// of the opponent's relative direction; aiming away is a MISS with
/// feedback.
///
/// CRITICAL demo rule (kept from v5): if heading data is unavailable,
/// uncalibrated, non-finite or stale, the shot falls back to the v5
/// centred-aim behaviour and still counts as a body hit. Firing must
/// never silently do nothing.

enum HeadingShotOutcome { coneHit, coneMiss, fallbackHit }

class HeadingShotResult {
  const HeadingShotResult(this.outcome, {this.errorDeg});
  final HeadingShotOutcome outcome;

  /// Absolute angular error vs the target direction, when heading was used.
  final double? errorDeg;
  bool get isHit => outcome != HeadingShotOutcome.coneMiss;
  bool get usedFallback => outcome == HeadingShotOutcome.fallbackHit;
}

/// Default generous half-angle of the hit cone, in degrees.
const double defaultConeDeg = 40.0;

/// Heading samples older than this are treated as unavailable.
const int headingStaleMs = 3000;

/// Pure-logic shot evaluation shared by host, client pre-check and tests.
///
/// [aimHeadingDeg] is the shooter's heading relative to their calibration
/// reference (0 = facing opponent/centre at calibration time).
/// [targetDirectionDeg] is where the target sits in that same frame
/// (0 for a 1v1 opponent across the centre; see [relativeBearingDeg]).
HeadingShotResult evaluateHeadingShot({
  required double? aimHeadingDeg,
  double targetDirectionDeg = 0,
  double coneDeg = defaultConeDeg,
  required bool calibrated,
  int? sampleAgeMs,
  int staleMs = headingStaleMs,
}) {
  if (!calibrated ||
      aimHeadingDeg == null ||
      !aimHeadingDeg.isFinite ||
      !targetDirectionDeg.isFinite ||
      sampleAgeMs == null ||
      sampleAgeMs < 0 ||
      sampleAgeMs > staleMs) {
    return const HeadingShotResult(HeadingShotOutcome.fallbackHit);
  }
  final cone = coneDeg.clamp(5.0, 90.0);
  final error = normalizeAngleDiff(aimHeadingDeg, targetDirectionDeg).abs();
  return HeadingShotResult(
    error <= cone
        ? HeadingShotOutcome.coneHit
        : HeadingShotOutcome.coneMiss,
    errorDeg: error,
  );
}

/// Relative direction (degrees) from one player to another when everyone
/// stands around a circle facing the centre and calibrated facing centre.
///
/// Indices are positions in the sorted player list. 2 players: opponent is
/// straight ahead (0). 4 players: opposite is 0, neighbours are ±45, so
/// you must actually turn toward a side player to hit them. 3 players:
/// opponents sit at ±30.
double relativeBearingDeg(int fromIndex, int toIndex, int playerCount) {
  if (playerCount < 2 || fromIndex == toIndex) return 0;
  (double, double) pos(int i) {
    final a = 2 * math.pi * i / playerCount;
    return (math.cos(a), math.sin(a));
  }

  final (fx, fy) = pos(fromIndex);
  final (tx, ty) = pos(toIndex);
  // Facing the centre from (fx, fy) means facing direction (-fx, -fy).
  final facing = math.atan2(-fy, -fx);
  final toTarget = math.atan2(ty - fy, tx - fx);
  return wrapAngleDegrees((toTarget - facing) / radians);
}

/// Direction damage came from, relative to where the victim is currently
/// aiming: 0 = straight ahead, +90 = from the right, ±180 = behind.
/// Used to draw the red hit-direction arc. Falls back to 0 (ahead) when
/// the victim has no calibrated heading.
double damageDirectionDeg({
  required double? victimAimDeg,
  required double shooterBearingDeg,
  required bool victimCalibrated,
}) {
  if (!victimCalibrated || victimAimDeg == null || !victimAimDeg.isFinite) {
    return 0;
  }
  return normalizeAngleDiff(shooterBearingDeg, victimAimDeg);
}
