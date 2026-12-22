import 'package:flame_audio/flame_audio.dart';

import '../game/blaster.dart';
import '../game/enemy.dart';
import 'settings.dart';

/// Testable playback hook invoked for every SFX call made through [SoundEngine].
typedef AudioEventCallback = void Function(String asset, double volume);

/// Centralized, lifecycle-safe audio engine for weapons, enemies, ambience,
/// footsteps, impacts, and player feedback.
///
/// Always obeys [Settings.effectiveEffectsVolume] and
/// [Settings.effectiveMusicVolume] so muting or lowering sliders silences
/// one-shots AND looping engines/ambience immediately.
class SoundEngine {
  SoundEngine({this.onEvent, this.headless = false});

  /// Optional test hook capturing every triggered sound + effective volume.
  final AudioEventCallback? onEvent;

  /// When true, skips platform `FlameAudio` calls (used in unit/widget tests).
  final bool headless;

  static const String emptyClickWav = 'weapons/empty_click.wav';
  static const String weaponSwitchWav = 'weapons/weapon_switch.wav';
  static const String enemyFireDroneWav = 'enemy/enemy_fire_drone.wav';
  static const String enemyFireTankWav = 'enemy/enemy_fire_tank.wav';
  static const String enemyFireCarrierWav = 'enemy/enemy_fire_carrier.wav';
  static const String enemyDeathWav = 'enemy/enemy_death.wav';
  static const String tankRumbleWav = 'enemy/tank_rumble.wav';
  static const String bulletImpactWav = 'enemy/bullet_impact.wav';
  static const String playerHurtWav = 'sfx/player_hurt.wav';
  static const String playerDeathWav = 'sfx/player_death.wav';
  static const String footstep1Wav = 'sfx/footstep_1.wav';
  static const String footstep2Wav = 'sfx/footstep_2.wav';
  static const String waveStartWav = 'sfx/wave_start.wav';
  static const String headshotPingWav = 'sfx/headshot_ping.wav';
  static const String ambientBedWav = 'sfx/ambient_bed.wav';
  static const String shipEngineWav = 'enemy_move.wav';

  static const List<String> preloadAssets = <String>[
    'weapons/pistol_fire.wav',
    'weapons/smg_fire.wav',
    'weapons/shotgun_fire.wav',
    'weapons/sniper_fire.wav',
    'weapons/pistol_reload.wav',
    'weapons/smg_reload.wav',
    'weapons/shotgun_reload.wav',
    'weapons/sniper_reload.wav',
    emptyClickWav,
    weaponSwitchWav,
    enemyFireDroneWav,
    enemyFireTankWav,
    enemyFireCarrierWav,
    enemyDeathWav,
    bulletImpactWav,
    playerHurtWav,
    playerDeathWav,
    footstep1Wav,
    footstep2Wav,
    waveStartWav,
    headshotPingWav,
    'hit.wav',
    'enemy_attack.wav',
    'game_over.wav',
    'siege/armor.wav',
    'siege/blast.wav',
    'siege/impact.wav',
    'siege/shield.wav',
    'siege/victory.wav',
    'siege/defeat.wav',
    'siege/warning.wav',
    'siege/select.wav',
  ];

  final Map<String, AudioPool> _pools = <String, AudioPool>{};
  AudioPlayer? _ambientPlayer;
  AudioPlayer? _shipEnginePlayer;
  AudioPlayer? _tankRumblePlayer;

  bool _disposed = false;
  bool _paused = false;
  bool _ambientActive = false;
  bool _shipActive = false;
  bool _tankActive = false;
  int _stepToggle = 0;
  int _lastFootstepMs = 0;
  double _stepAccumDeg = 0.0;

  /// Pre-creates lightweight SFX pools so weapon shots trigger with low latency.
  Future<void> preload() async {
    if (_disposed || headless) return;
    for (final name in preloadAssets) {
      if (_disposed) return;
      if (_pools.containsKey(name)) continue;
      try {
        final maxPlayers = name.contains('_fire.wav') ? 4 : 2;
        final pool = await FlameAudio.createPool(name, maxPlayers: maxPlayers);
        if (_disposed) {
          await pool.dispose();
          return;
        }
        _pools[name] = pool;
      } on Object {
        continue;
      }
    }
  }

  /// Plays a single SFX asset scaled by [Settings.effectiveEffectsVolume].
  Future<void> playSfx(String asset, {double volume = 0.85}) async {
    if (_disposed || _paused) return;
    final scaled =
        (Settings.current.effectiveEffectsVolume * volume).clamp(0.0, 1.0);
    if (scaled <= 0.0) return;
    onEvent?.call(asset, scaled);
    if (headless) return;
    final pool = _pools[asset];
    if (pool != null) {
      try {
        await pool.start(volume: scaled);
        return;
      } on Object {
        // Fallback to direct FlameAudio.play below.
      }
    }
    try {
      await FlameAudio.play(asset, volume: scaled);
    } on Object {
      // Ignore audio failures on headless devices.
    }
  }

  // ---- Convenience domain events ----

  Future<void> playWeaponFire(BlasterType blaster) =>
      playSfx(blaster.fireSound, volume: 0.95);

  Future<void> playWeaponReload(BlasterType blaster) =>
      playSfx(blaster.reloadSound, volume: 0.82);

  Future<void> playEmptyClick() => playSfx(emptyClickWav, volume: 0.78);

  Future<void> playWeaponSwitch() => playSfx(weaponSwitchWav, volume: 0.75);

  Future<void> playImpact({bool armor = false, bool headshot = false}) async {
    if (headshot) {
      await playSfx(headshotPingWav, volume: 0.92);
    } else if (armor) {
      await playSfx('siege/armor.wav', volume: 0.76);
      await playSfx(bulletImpactWav, volume: 0.48);
    } else {
      await playSfx('hit.wav', volume: 0.82);
      await playSfx(bulletImpactWav, volume: 0.45);
    }
  }

  Future<void> playEnemyFire(EnemyType type) {
    final asset = switch (type) {
      EnemyType.tank => enemyFireTankWav,
      EnemyType.carrier => enemyFireCarrierWav,
      EnemyType.drone || EnemyType.interceptor => enemyFireDroneWav,
    };
    return playSfx(asset, volume: type == EnemyType.carrier ? 0.88 : 0.68);
  }

  Future<void> playEnemyDeath() async {
    await playSfx(enemyDeathWav, volume: 0.88);
    await playSfx('siege/blast.wav', volume: 0.55);
  }

  Future<void> playPlayerHurt() => playSfx(playerHurtWav, volume: 0.92);

  Future<void> playPlayerDeath() => playSfx(playerDeathWav, volume: 0.95);

  Future<void> playWaveStart() => playSfx(waveStartWav, volume: 0.82);

  Future<void> playShield() => playSfx('siege/shield.wav', volume: 0.80);

  Future<void> playVictory() => playSfx('siege/victory.wav', volume: 0.90);

  Future<void> playDefeat() async {
    await playSfx('siege/defeat.wav', volume: 0.90);
    await playSfx('game_over.wav', volume: 0.45);
  }

  /// Plays alternating soft tactical footsteps when player turns/moves briskly.
  void accumulateAimMovement(double deltaDegrees, int nowMs) {
    if (_disposed || _paused) return;
    _stepAccumDeg += deltaDegrees.abs();
    if (_stepAccumDeg >= 26.0 && nowMs - _lastFootstepMs >= 360) {
      _stepAccumDeg = 0.0;
      _lastFootstepMs = nowMs;
      final stepAsset = _stepToggle.isEven ? footstep1Wav : footstep2Wav;
      _stepToggle++;
      playSfx(stepAsset, volume: 0.34);
    }
  }

  /// Updates ambient room/arena bed according to [Settings.effectiveMusicVolume].
  Future<void> updateAmbient({required bool active}) async {
    if (_disposed) return;
    final vol = (Settings.current.effectiveMusicVolume * 0.45).clamp(0.0, 1.0);
    final shouldPlay = active && !_paused && vol > 0.0;
    if (!shouldPlay) {
      await _stopAmbient();
      return;
    }
    if (headless) {
      if (!_ambientActive) {
        _ambientActive = true;
        onEvent?.call(ambientBedWav, vol);
      }
      return;
    }
    try {
      if (!_ambientActive || _ambientPlayer == null) {
        _ambientActive = true;
        _ambientPlayer = await FlameAudio.loop(ambientBedWav, volume: vol);
      } else {
        await _ambientPlayer!.setVolume(vol);
      }
    } on Object {
      _ambientActive = false;
    }
  }

  /// Dynamically scales ship-engine & heavy-tank rumble loops by proximity.
  Future<void> updateEnemyMovementLoops({
    required bool hasAirShips,
    required bool hasTanks,
    required double closestAirProgress,
    required double closestTankProgress,
  }) async {
    if (_disposed) return;
    final fxVol = Settings.current.effectiveEffectsVolume;
    final wantShip = hasAirShips && !_paused && fxVol > 0.0;
    final wantTank = hasTanks && !_paused && fxVol > 0.0;

    final shipVol =
        (fxVol * (0.08 + 0.16 * closestAirProgress.clamp(0.0, 1.0)))
            .clamp(0.0, 0.35);
    final tankVol =
        (fxVol * (0.10 + 0.18 * closestTankProgress.clamp(0.0, 1.0)))
            .clamp(0.0, 0.38);

    if (!wantShip) {
      await _stopShip();
    } else if (headless) {
      if (!_shipActive) {
        _shipActive = true;
        onEvent?.call(shipEngineWav, shipVol);
      }
    } else {
      try {
        if (!_shipActive || _shipEnginePlayer == null) {
          _shipActive = true;
          _shipEnginePlayer =
              await FlameAudio.loop(shipEngineWav, volume: shipVol);
        } else {
          await _shipEnginePlayer!.setVolume(shipVol);
        }
      } on Object {
        _shipActive = false;
      }
    }

    if (!wantTank) {
      await _stopTank();
    } else if (headless) {
      if (!_tankActive) {
        _tankActive = true;
        onEvent?.call(tankRumbleWav, tankVol);
      }
    } else {
      try {
        if (!_tankActive || _tankRumblePlayer == null) {
          _tankActive = true;
          _tankRumblePlayer =
              await FlameAudio.loop(tankRumbleWav, volume: tankVol);
        } else {
          await _tankRumblePlayer!.setVolume(tankVol);
        }
      } on Object {
        _tankActive = false;
      }
    }
  }

  /// Pauses all looping audio immediately (e.g. app backgrounded / pause menu).
  Future<void> pauseLoops() async {
    _paused = true;
    await _stopAmbient();
    await _stopShip();
    await _stopTank();
  }

  /// Allows looping audio to resume on next update call.
  void resumeLoops() {
    _paused = false;
  }

  /// Re-evaluates all looping audio immediately after mute/volume changes.
  Future<void> syncVolumes({required bool ambientActive}) async {
    await updateAmbient(active: ambientActive);
    if (Settings.current.effectiveEffectsVolume <= 0.0) {
      await _stopShip();
      await _stopTank();
    }
  }

  Future<void> _stopAmbient() async {
    if (!_ambientActive && _ambientPlayer == null) return;
    _ambientActive = false;
    final p = _ambientPlayer;
    _ambientPlayer = null;
    try {
      await p?.stop();
      await p?.dispose();
    } on Object {
      // Ignore teardown errors.
    }
  }

  Future<void> _stopShip() async {
    if (!_shipActive && _shipEnginePlayer == null) return;
    _shipActive = false;
    final p = _shipEnginePlayer;
    _shipEnginePlayer = null;
    try {
      await p?.stop();
      await p?.dispose();
    } on Object {
      // Ignore teardown errors.
    }
  }

  Future<void> _stopTank() async {
    if (!_tankActive && _tankRumblePlayer == null) return;
    _tankActive = false;
    final p = _tankRumblePlayer;
    _tankRumblePlayer = null;
    try {
      await p?.stop();
      await p?.dispose();
    } on Object {
      // Ignore teardown errors.
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await pauseLoops();
    for (final pool in _pools.values) {
      try {
        await pool.dispose();
      } on Object {
        // Ignore pool dispose errors.
      }
    }
    _pools.clear();
  }
}
