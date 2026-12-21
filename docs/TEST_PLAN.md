# Test Plan

## Automated Verification (GitHub Actions `android-apk.yml`)
- `flutter pub get --enforce-lockfile`
- `flutter analyze`
- `flutter test --reporter expanded` covering:
  - Aim math, projection, gyro/drag/clap (`aim_math_test.dart`, `controls_test.dart`)
  - Enemy stats, waves, pooling (`enemy_logic_test.dart`, `wave_manager_test.dart`, `classic_baseline_test.dart`)
  - 3D models, `enemyOrigin` pitch alignment, `Referee` modelName parity (`model_geometry_test.dart`)
  - LAN TCP/UDP discovery, races, reconnects, slow readers, host loss (`network_test.dart`, `squad_test.dart`)
  - Native vision parsing, unknown marker rejection, stale timeout, permission denial, missing plugin (`native_vision_test.dart`)
  - Orientation transform, dedup, out-of-order rejection, `RegistrationRegistry`, `SharedArenaConfig`, Level 1 vs Level 2 `VisibilityOutcome`, `GameMode`, `Settings` (`lightwars_complete_test.dart`, `lightwars_systems_test.dart`)
  - Widget tests (`widget_test.dart`, `combat_widget_test.dart`)
- Native CMake + NDK `28.2.13676358` compilation (`libapriltag_jni.so`), Kotlin compilation, R8 shrinking, `apksigner verify`, SHA-256 sums, `< 40 MB` size gate.

## Physical Device Validation Checklist (Pending Real Hardware)
- [ ] Rear camera `Texture` preview renders smoothly with correct orientation (portrait & landscape)
- [ ] Printed `tag36h11` IDs `0, 1, 10, 20, 21` detected accurately with distance readout (`m`)
- [ ] Unknown tag IDs render red `UNK` and increment `REJ` without affecting hits
- [ ] Obscuring target tag triggers `DEGRADED` → `LOST` and reacquiring recovers cleanly
- [ ] Place tag `20` between phone and tag `1`, register cover, confirm `OCCLUDED BY COVER`
- [ ] Verify two phones on same Wi-Fi router discover each other and start 1v1 / 2p match
- [ ] Verify mobile hotspot fallback when router uses client isolation
- [ ] Verify camera-denied falls back to Grid Arena; gyro-absent runs in `LITE` Touch mode
- [ ] Measure FPS, RAM (`adb shell dumpsys meminfo`), battery & thermal behavior on 2 GB RAM phone
- [ ] Verify M416 fire, enemy attack, thruster loop, volume sliders, mute, and pause/resume lifecycle
