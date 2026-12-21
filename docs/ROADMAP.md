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
- [x] Native Android **CameraX + Flutter `SurfaceTexture`** engine (`NativeVisionController.kt`, zero full-frame copies over Platform Channels)
- [x] Vendored **AprilTag v3.4.2 (`tag36h11`)** pure-C library compiled via **CMake + NDK `28.2.13676358` + JNI** (`apriltag_jni.cpp`)
- [x] **Live Marker AR** diagnostic & cover-occlusion screen (`MarkerArScreen`) wired to `MarkerTracker` & `TrackingManager`

## Pending / Physical-Device Only
- [ ] Physical two-phone camera verification with printed `tag36h11` markers (`docs/APRILTAG_SETUP.md`)
- [ ] End-to-end two-phone live marker hit sync over LAN TCP/UDP (currently single-device hit/cover prototype + LAN virtual squad battle are verified separately)
- [ ] Low-end (2 GB RAM) FPS / RAM / thermal profiling (`30 FPS` preview, `10–15 FPS` vision target)
- [ ] Shared multi-phone calibration across stationary arena anchor markers
- [ ] Optional ARCore Depth API occlusion tier for `ADVANCED` devices
- [ ] Release keystore signing in GitHub Secrets for Play Store / GitHub Releases distribution
