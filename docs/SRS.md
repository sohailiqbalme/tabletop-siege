# Software Requirements Specification (SRS)

## Product Vision
**Tabletop Siege** (with integrated **LightWars Lite** camera-AR foundation) is an offline-first Android AR combat game running on budget smartphones (API 24+, 2 GB RAM+, no mandatory gyroscope, ARCore, or internet).

## Implementation Status Matrix
| Component | Status | Notes |
| --- | --- | --- |
| Flutter architecture & 3D ship engine | **CI BUILD VERIFIED** | `ShipRenderer`, `model_geometry.dart`, `Referee` hitbox parity |
| Offline LAN multiplayer (2–4p, 1v1 Duel) | **CI BUILD VERIFIED** | `MulticastLock`, `/24` broadcasts, host beacons, `anyIPv4`, 1-tap `ENTER`/`READY` |
| Device capability profiles & Diagnostics | **CI BUILD VERIFIED** | `MainActivity.kt` `deviceInfo`, `LITE`/`STANDARD`/`ADVANCED` |
| Blaster loadouts, energy & reload | **AUTOMATED TEST VERIFIED** | `M416 Pulse`, `Viper Rail`, `Scatter Arc` |
| Audio volumes, mute, battery saver & reset | **AUTOMATED TEST VERIFIED** | `Settings` + `SiegeGame` volume scaling |
| Native CameraX + SurfaceTexture | **IMPLEMENTED** | Compiling in CI (awaiting final NDK verification) |
| AprilTag v3.4.2 C/JNI (`tag36h11`) | **IMPLEMENTED** | Vendored `712 KB` C core + zero-copy/reusable scratch JNI |
| Player Registration & printable markers | **IMPLEMENTED** | `RegistrationRegistry`, `RegistrationScreen`, 7 genuine `tag36h11` PNGs |
| Shared Arena Calibration & Level 1/2 Cover | **IMPLEMENTED** | `SharedArenaConfig`, `ArenaCalibrationScreen`, `VisibilityOutcome` |
| Multi-phone live Camera AR match sync | **PENDING** | Virtual LAN 2–4p is implemented; live tag-hit LAN packet sync next |
| Optional ARCore Depth / Markerless AI | **PENDING / EXPERIMENTAL** | Deferred behind feature flags until physical tests pass |
| Physical multi-phone & 2 GB RAM QA | **PHYSICAL DEVICE PENDING** | No physical Android devices attached in CI environment |

## Non-Functional Targets
- Minimum Android: **API 24** (Android 7.0+)
- Target RAM: **2 GB+**, **30 FPS** camera preview, **5–15 FPS** adaptive vision analysis
- Split APK size budget: **`< 40 MB`** per ABI (target `< 30 MB` ARM64, `< 25 MB` ARM32)
- Zero internet required during local matches
