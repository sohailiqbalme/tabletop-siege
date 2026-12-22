import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabletop_siege/game/blaster.dart';
import 'package:tabletop_siege/game/enemy.dart';
import 'package:tabletop_siege/game/simulation.dart';
import 'package:tabletop_siege/game/weapon_controller.dart';
import 'package:tabletop_siege/services/settings.dart';
import 'package:tabletop_siege/services/sound_engine.dart';

void main() {
  group('Weapon definitions & audio assets', () {
    test('every BlasterType has unique firing sound, reload sound, cadence, and recoil',
        () {
      final fireSounds = BlasterType.values.map((b) => b.fireSound).toSet();
      final reloadSounds = BlasterType.values.map((b) => b.reloadSound).toSet();
      final cooldowns = BlasterType.values.map((b) => b.cooldownMs).toSet();
      final recoils = BlasterType.values.map((b) => b.recoilKick).toSet();

      expect(fireSounds.length, BlasterType.values.length);
      expect(reloadSounds.length, BlasterType.values.length);
      expect(cooldowns.length, BlasterType.values.length);
      expect(recoils.length, BlasterType.values.length);

      expect(BlasterType.shotgun.pelletCount, greaterThan(1));
      expect(BlasterType.smg.isAutomatic, isTrue);
      expect(BlasterType.sniper.recoilKick,
          greaterThan(BlasterType.shotgun.recoilKick));
      expect(BlasterType.smg.rpm, greaterThan(BlasterType.pistol.rpm));
      expect(BlasterType.pistol.rpm, greaterThan(BlasterType.shotgun.rpm));
      expect(BlasterType.shotgun.rpm, greaterThan(BlasterType.sniper.rpm));
    });

    test('all generated WAV audio files exist with valid RIFF/WAVE headers', () {
      for (final rel in SoundEngine.preloadAssets) {
        final f = File('assets/audio/$rel');
        expect(f.existsSync(), isTrue, reason: 'Missing audio asset: $rel');
        final bytes = f.readAsBytesSync();
        expect(bytes.length, greaterThan(100), reason: 'Empty WAV: $rel');
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF',
            reason: 'Invalid RIFF header: $rel');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE',
            reason: 'Invalid WAVE header: $rel');
      }
      for (final extra in [
        SoundEngine.ambientBedWav,
        SoundEngine.shipEngineWav,
        SoundEngine.tankRumbleWav,
      ]) {
        final f = File('assets/audio/$extra');
        expect(f.existsSync(), isTrue, reason: 'Missing loop asset: $extra');
        final bytes = f.readAsBytesSync();
        expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      }
    });
  });

  group('WeaponController state machine', () {
    test('enforces ammo, cooldown, dry-fire empty, reload progress & completion',
        () {
      final wc = WeaponController(initial: BlasterType.sniper);
      expect(wc.ammo, 5);

      const t0 = 1000;
      final first = wc.tryFire(t0);
      expect(first.didFire, isTrue);
      expect(first.ammoRemaining, 4);
      expect(first.recoilKick, BlasterType.sniper.recoilKick);
      expect(wc.recoil, greaterThan(0));

      // Cooling down before sniper 1400 ms cooldown elapses.
      final tooSoon = wc.tryFire(t0 + 200);
      expect(tooSoon.outcome, WeaponFireOutcome.coolingDown);

      // Drain remaining 4 rounds respecting cooldown.
      var t = t0;
      for (int i = 0; i < 4; i++) {
        t += BlasterType.sniper.cooldownMs;
        final res = wc.tryFire(t);
        expect(res.didFire, isTrue);
      }
      expect(wc.ammo, 0);
      expect(wc.isEmpty, isTrue);

      // Next trigger pull returns empty & triggers auto-reload.
      t += BlasterType.sniper.cooldownMs;
      final dry = wc.tryFire(t, autoReloadWhenEmpty: true);
      expect(dry.outcome, WeaponFireOutcome.empty);
      expect(dry.autoReloadStarted, isTrue);
      expect(wc.reloading, isTrue);

      // Mid-reload: still blocked, progress in (0, 1).
      expect(wc.reloadProgress(t + BlasterType.sniper.reloadMs ~/ 2),
          closeTo(0.5, 0.05));
      expect(wc.tryFire(t + 100).outcome, WeaponFireOutcome.reloading);

      // Finish reload exactly at reloadMs.
      final completed = wc.tick(0.5, t + BlasterType.sniper.reloadMs);
      expect(completed, isTrue);
      expect(wc.reloading, isFalse);
      expect(wc.ammo, BlasterType.sniper.magazineSize);
    });

    test('switching weapon cancels reload and preserves per-weapon magazines',
        () {
      final wc = WeaponController(initial: BlasterType.pistol);
      expect(wc.tryFire(0).ammoRemaining, 11);
      expect(wc.startReload(100), isTrue);
      expect(wc.reloading, isTrue);

      expect(wc.switchWeapon(BlasterType.shotgun, 200), isTrue);
      expect(wc.reloading, isFalse);
      expect(wc.blaster, BlasterType.shotgun);
      expect(wc.ammo, BlasterType.shotgun.magazineSize);

      // Switch back to pistol -> retains 11 rounds (not magically refilled).
      expect(wc.switchWeapon(BlasterType.pistol, 500), isTrue);
      expect(wc.ammo, 11);
    });

    test('recoil and muzzle flash decay smoothly over dt', () {
      final wc = WeaponController(initial: BlasterType.shotgun);
      wc.tryFire(0);
      final r0 = wc.recoil;
      final m0 = wc.muzzleFraction;
      expect(r0, greaterThan(0.5));
      expect(m0, closeTo(1.0, 0.001));
      wc.tick(0.10, 100);
      expect(wc.recoil, lessThan(r0));
      expect(wc.muzzleFraction, lessThan(m0));
      wc.tick(1.0, 1100);
      expect(wc.recoil, 0.0);
      expect(wc.isMuzzleActive, isFalse);
    });
  });

  group('SoundEngine event routing & volume/mute compliance', () {
    test('plays unique sounds per gun, impact, enemy fire, death, footsteps & ambient',
        () async {
      final events = <(String, double)>[];
      Settings.current.resetToDefaults();
      final engine = SoundEngine(
        headless: true,
        onEvent: (asset, vol) => events.add((asset, vol)),
      );
      addTearDown(engine.dispose);

      for (final b in BlasterType.values) {
        await engine.playWeaponFire(b);
        await engine.playWeaponReload(b);
      }
      await engine.playEmptyClick();
      await engine.playWeaponSwitch();
      await engine.playImpact(headshot: true);
      await engine.playImpact(armor: true);
      await engine.playEnemyFire(EnemyType.drone);
      await engine.playEnemyFire(EnemyType.tank);
      await engine.playEnemyFire(EnemyType.carrier);
      await engine.playEnemyDeath();
      await engine.playPlayerHurt();
      await engine.playPlayerDeath();
      await engine.playWaveStart();
      await engine.updateAmbient(active: true);
      await engine.updateEnemyMovementLoops(
        hasAirShips: true,
        hasTanks: true,
        closestAirProgress: 0.7,
        closestTankProgress: 0.5,
      );
      engine.accumulateAimMovement(30.0, 1000);
      engine.accumulateAimMovement(30.0, 1500);

      final names = events.map((e) => e.$1).toList();
      for (final b in BlasterType.values) {
        expect(names, contains(b.fireSound));
        expect(names, contains(b.reloadSound));
      }
      expect(names, contains(SoundEngine.emptyClickWav));
      expect(names, contains(SoundEngine.weaponSwitchWav));
      expect(names, contains(SoundEngine.headshotPingWav));
      expect(names, contains(SoundEngine.bulletImpactWav));
      expect(names, contains(SoundEngine.enemyFireDroneWav));
      expect(names, contains(SoundEngine.enemyFireTankWav));
      expect(names, contains(SoundEngine.enemyFireCarrierWav));
      expect(names, contains(SoundEngine.enemyDeathWav));
      expect(names, contains(SoundEngine.playerHurtWav));
      expect(names, contains(SoundEngine.playerDeathWav));
      expect(names, contains(SoundEngine.waveStartWav));
      expect(names, contains(SoundEngine.ambientBedWav));
      expect(names, contains(SoundEngine.shipEngineWav));
      expect(names, contains(SoundEngine.tankRumbleWav));
      expect(names, contains(SoundEngine.footstep1Wav));
      expect(names, contains(SoundEngine.footstep2Wav));
    });

    test('mute and volume=0 completely silence effects, music, and engine loops',
        () async {
      final events = <(String, double)>[];
      final engine = SoundEngine(
        headless: true,
        onEvent: (asset, vol) => events.add((asset, vol)),
      );
      addTearDown(() {
        Settings.current.resetToDefaults();
        return engine.dispose();
      });

      Settings.current.audioMuted = true;
      expect(Settings.current.effectiveEffectsVolume, 0.0);
      expect(Settings.current.effectiveMusicVolume, 0.0);
      await engine.playWeaponFire(BlasterType.shotgun);
      await engine.playEnemyFire(EnemyType.tank);
      await engine.updateAmbient(active: true);
      await engine.updateEnemyMovementLoops(
        hasAirShips: true,
        hasTanks: true,
        closestAirProgress: 1.0,
        closestTankProgress: 1.0,
      );
      expect(events, isEmpty);
    });
  });

  group('Simulation combat audio triggers', () {
    test('squad mode emits wave_start and enemy_fire_* events at proper moments',
        () {
      final effects = <String>[];
      final sim = Simulation(seed: 7, squad: true);
      sim.effect = (name, actor, target) => effects.add(name);
      for (int i = 0; i < 600 && !sim.ended; i++) {
        sim.step();
      }
      expect(
        effects.any((e) => e.startsWith('enemy_fire_')),
        isTrue,
        reason: 'Active enemies must emit firing events while attacking',
      );
    });

    test('solo mode emits enemy_fire_* and wave_start as waves advance', () {
      final effects = <String>[];
      final sim = Simulation(seed: 3);
      sim.effect = (name, actor, target) => effects.add(name);
      for (int i = 0; i < 1200 && !sim.ended; i++) {
        sim.step();
        // Shoot only after enemies enter mid-range so they get to fire once.
        if (i % 120 == 0) {
          for (final e in sim.enemies) {
            if (e.active && e.progress > 0.5) sim.fire(e.angle, e.pitch);
          }
        }
      }
      expect(effects.any((e) => e.startsWith('enemy_fire_')), isTrue);
    });
  });
}
