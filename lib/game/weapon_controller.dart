import 'dart:math' as math;

import 'blaster.dart';

/// Outcome of attempting to pull the trigger via [WeaponController.tryFire].
enum WeaponFireOutcome {
  fired,
  empty,
  reloading,
  coolingDown,
}

/// Snapshot emitted when [WeaponController.tryFire] runs.
class WeaponFireResult {
  const WeaponFireResult({
    required this.outcome,
    required this.blaster,
    required this.ammoRemaining,
    required this.magazineSize,
    this.recoilKick = 0.0,
    this.pelletCount = 0,
    this.spreadDegrees = 0.0,
    this.autoReloadStarted = false,
  });

  final WeaponFireOutcome outcome;
  final BlasterType blaster;
  final int ammoRemaining;
  final int magazineSize;
  final double recoilKick;
  final int pelletCount;
  final double spreadDegrees;
  final bool autoReloadStarted;

  bool get didFire => outcome == WeaponFireOutcome.fired;
}

/// Pure-Dart shared weapon state machine for Solo, Training, Squad, Duel & AR.
///
/// Tracks per-weapon magazine ammo, weapon-specific fire rate cooldowns,
/// empty dry-fire detection, reload progress `[0..1]`, recoil decay, and
/// muzzle-flash timing so every gun behaves distinctly and deterministically.
class WeaponController {
  WeaponController({BlasterType initial = BlasterType.pistol})
      : _blaster = initial {
    for (final b in BlasterType.values) {
      _magazines[b] = b.magazineSize;
    }
  }

  final Map<BlasterType, int> _magazines = <BlasterType, int>{};
  BlasterType _blaster;
  int _nextFireMs = 0;
  bool _reloading = false;
  int _reloadStartMs = 0;
  int _reloadEndMs = 0;
  double _recoil = 0.0;
  double _muzzleLeft = 0.0;
  double _muzzleMax = 0.1;

  BlasterType get blaster => _blaster;
  int get ammo => _magazines[_blaster] ?? _blaster.magazineSize;
  int get magazineSize => _blaster.magazineSize;
  bool get reloading => _reloading;
  double get recoil => _recoil;
  double get recoilPixels => _recoil * _blaster.recoilKick;
  double get muzzleFraction =>
      _muzzleMax <= 0 ? 0.0 : (_muzzleLeft / _muzzleMax).clamp(0.0, 1.0);
  bool get isMuzzleActive => _muzzleLeft > 0.0;
  bool get isEmpty => ammo <= 0;

  double reloadProgress(int nowMs) {
    if (!_reloading) return 0.0;
    final total = math.max(1, _reloadEndMs - _reloadStartMs);
    return ((nowMs - _reloadStartMs) / total).clamp(0.0, 1.0);
  }

  /// Switches active weapon cleanly, canceling any in-progress reload and
  /// preserving each weapon's individual magazine count.
  bool switchWeapon(BlasterType next, int nowMs) {
    if (_blaster == next) return false;
    _blaster = next;
    _reloading = false;
    _reloadStartMs = 0;
    _reloadEndMs = 0;
    _nextFireMs = nowMs + 140; // brief swap delay
    return true;
  }

  /// Refills every weapon magazine (round reset / rematch).
  void resetAll() {
    for (final b in BlasterType.values) {
      _magazines[b] = b.magazineSize;
    }
    _reloading = false;
    _reloadStartMs = 0;
    _reloadEndMs = 0;
    _nextFireMs = 0;
    _recoil = 0.0;
    _muzzleLeft = 0.0;
  }

  /// Starts reloading the active weapon if not already full or reloading.
  bool startReload(int nowMs) {
    if (_reloading || ammo >= magazineSize) return false;
    _reloading = true;
    _reloadStartMs = nowMs;
    _reloadEndMs = nowMs + _blaster.reloadMs;
    return true;
  }

  /// Cancels any active reload (e.g. round over / death / weapon swap).
  void cancelReload() {
    _reloading = false;
    _reloadStartMs = 0;
    _reloadEndMs = 0;
  }

  /// Attempts to fire the active weapon at [nowMs].
  WeaponFireResult tryFire(int nowMs, {bool autoReloadWhenEmpty = true}) {
    // Finish reload right on time if caller didn't call tick() first.
    tick(0.0, nowMs);

    if (_reloading) {
      return WeaponFireResult(
        outcome: WeaponFireOutcome.reloading,
        blaster: _blaster,
        ammoRemaining: ammo,
        magazineSize: magazineSize,
      );
    }
    if (nowMs < _nextFireMs) {
      return WeaponFireResult(
        outcome: WeaponFireOutcome.coolingDown,
        blaster: _blaster,
        ammoRemaining: ammo,
        magazineSize: magazineSize,
      );
    }
    if (ammo <= 0) {
      final started = autoReloadWhenEmpty && startReload(nowMs);
      return WeaponFireResult(
        outcome: WeaponFireOutcome.empty,
        blaster: _blaster,
        ammoRemaining: 0,
        magazineSize: magazineSize,
        autoReloadStarted: started,
      );
    }

    final nextAmmo = math.max(0, ammo - 1);
    _magazines[_blaster] = nextAmmo;
    _nextFireMs = nowMs + _blaster.cooldownMs;
    _recoil = (_recoil + 0.88).clamp(0.0, 1.35);
    _muzzleMax = _blaster.muzzleDuration;
    _muzzleLeft = _muzzleMax;

    return WeaponFireResult(
      outcome: WeaponFireOutcome.fired,
      blaster: _blaster,
      ammoRemaining: nextAmmo,
      magazineSize: magazineSize,
      recoilKick: _blaster.recoilKick,
      pelletCount: _blaster.pelletCount,
      spreadDegrees: _blaster.spreadDegrees,
    );
  }

  /// Advances recoil/muzzle decay and completes reload on schedule.
  /// Returns `true` on the exact frame a reload finishes.
  bool tick(double dtSeconds, int nowMs) {
    if (dtSeconds > 0) {
      final decay = math.exp(-dtSeconds * 11.5);
      _recoil *= decay;
      if (_recoil < 0.005) _recoil = 0.0;
      _muzzleLeft = math.max(0.0, _muzzleLeft - dtSeconds);
    }
    if (_reloading && nowMs >= _reloadEndMs) {
      _reloading = false;
      _magazines[_blaster] = _blaster.magazineSize;
      return true;
    }
    return false;
  }
}
