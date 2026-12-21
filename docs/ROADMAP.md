# Development Roadmap

## Completed & Verified in CI (Flutter)
- [x] Core AR-Lite Flutter + Flame architecture, R8 release split APKs (`< 21 MB` each)
- [x] Offline LAN TCP/UDP multiplayer (`Host`, `Client`, `Discovery`, `MulticastLock`, subnet broadcasts, host beacons)
- [x] 2–4 player lobby with 1-tap `ENTER`, 1-tap `READY`, `1v1 Duel` shortcut, Team Alpha/Bravo badges
- [x] Device capability detection (`MainActivity.kt` + `DeviceCapabilityManager`) & `DiagnosticsScreen`
- [x] Adaptive `LITE` / `STANDARD` / `ADVANCED` quality profiles
- [x] Explicit `TrackingManager` state machine (`TRACKING` / `DEGRADED` / `LOST` / `RECOVERING`) + Pause/Safety check
- [x] Level 2 registered cover obstacle occlusion (`CoverManager`)
- [x] Selectable fictional blaster loadouts (`BlasterType`)
- [x] 3D projected starship renderer (`ShipRenderer`) matching raycast hitboxes + `Referee` modelName sync
- [x] Layered M416 gunshot, enemy attack, looping thruster engine hum, and siege combat audio cues
- [x] Session-linked `MarkerTracker` pure-Dart registry interface

## Pending / Future Research Phases
- [ ] Physical two-phone and low-end (2 GB RAM) benchmarking & FPS profiling
- [ ] Printed AprilTag marker pack + optional native C++/JNI detector plugin feeding `MarkerTracker`
- [ ] Real-world room anchor calibration across multiple phones for shared physical cardboard cover
- [ ] Optional ARCore Depth API occlusion tier for `ADVANCED` devices
- [ ] Expand Squad protocol & lobby UI beyond 4 players (5–8 player FFA / Team Battle / CTF)
- [ ] Release keystore signing in GitHub Secrets for Play Store / GitHub Releases distribution
