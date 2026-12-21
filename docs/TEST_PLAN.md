# Test Plan

## Automated (CI — GitHub Actions `android-apk.yml`)
- `flutter pub get --enforce-lockfile`
- `flutter analyze`
- `flutter test --reporter expanded` covering:
  - Angle wrapping, FOV projection, hit boundary, gyro/drag/clap math (`aim_math_test.dart`, `controls_test.dart`)
  - Enemy stats, damage, pooling reset (`enemy_logic_test.dart`, `wave_manager_test.dart`, `classic_baseline_test.dart`)
  - 3D cuboid parsing, gap misses, `enemyOrigin` pitch alignment, `Referee` modelName parity (`model_geometry_test.dart`)
  - LAN TCP/UDP discovery, races, reconnects, slow readers, host loss (`network_test.dart`, `squad_test.dart`)
  - LightWars Lite systems: quality profiles, tracking states, cover occlusion, blasters, marker registry, `DiagnosticsScreen` (`lightwars_systems_test.dart`)
  - Widget tests (`widget_test.dart`, `combat_widget_test.dart`)
- R8 release split-APK build, `apksigner verify`, SHA-256 sums, `< 40 MB` size gate.

## Physical Device Acceptance Checklist
- [ ] 2 phones on same Wi-Fi router discover each other (`ENTER` + 6-digit code) with mobile data OFF
- [ ] Mobile hotspot fallback works when router enables client isolation
- [ ] 2-player match starts immediately with 1-tap `READY` (no 4-player requirement)
- [ ] Gyro-absent / Touch-only phone auto-falls back cleanly into `LITE` profile
- [ ] Camera permission denied falls back to Grid Arena without crash
- [ ] Microphone permission denied disables clap shield silently
- [ ] Backgrounding / incoming call releases camera & pauses match cleanly
- [ ] M416 fire, enemy attack, thruster loop, armor/blast/victory/defeat sounds balanced
- [ ] 3D ships match hitbox edges and hold 30+ FPS on 2 GB RAM phone
- [ ] Registered cover barriers block shots cleanly when enabled
