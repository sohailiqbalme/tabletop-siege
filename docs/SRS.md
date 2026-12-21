# Software Requirements Specification (SRS)

## Product Overview
**Tabletop Siege** (incorporating the **LightWars Lite** accessibility architecture inside Flutter) is an offline-first Android AR-Lite combat game supporting budget smartphones (API 24+, 2 GB RAM+, no gyroscope/ARCore/internet required).

## Functional Requirements
1. **Hardware Compatibility & Profiles** (`DeviceCapabilityManager`, `DiagnosticsScreen`):
   - Probes RAM, low-RAM flag, Android API, CPU cores, OpenGL ES version, back camera, gyroscope, accelerometer, magnetometer, microphone, and ARCore installation.
   - Automatically classifies `LITE`, `STANDARD`, or `ADVANCED` quality profiles.
2. **Offline Local Multiplayer** (`Host`, `Client`, `Discovery`, `RoomScreen`):
   - Works on the same Wi-Fi router or a phone's mobile hotspot with zero internet.
   - Android `MulticastLock`, subnet `/24` broadcasts, limited broadcast, and proactive host beacons (1.2s interval).
   - **2–4 players** (2 players minimum), including **1v1 Duel** shortcut, 1-tap **ENTER** on nearby rooms, 1-tap **READY**, Team Alpha/Bravo badges, host approval, reconnect tokens, and authoritative `Referee` lag compensation.
3. **Gameplay Modes & Loadouts** (`StartScreen`, `GameScreen`, `BlasterType`):
   - Solo 3-Wave campaign, 20-second Training drill, 1v1 Duel, Squad Defense (2–4p).
   - Selectable blasters: **M416 Pulse** (balanced rapid), **Viper Rail** (2× damage), **Scatter Arc** (wide hit tolerance for Lite/Touch).
4. **Tracking Resilience & Physical Safety** (`TrackingManager`, Pause menu):
   - Explicit `TRACKING`, `DEGRADED`, `LOST`, and `RECOVERING` states.
   - Pause/safety dialog inside solo matches + play-area safety note on start screen.
5. **Cover Occlusion & Marker Seam** (`CoverManager`, `MarkerTracker`):
   - Level 2 registered stationary cover barriers block raycast shots and render in matching perspective.
   - Pure-Dart `MarkerTracker` registry validates session-linked markers and rejects unknown IDs (interface seam for future native AprilTag JNI integration).
6. **3D Starships & Tactical Audio** (`ShipRenderer`, `SiegeGame`):
   - Projected 3D faceted models (`scout`, `interceptor`, `tank`, `carrier`) sharing single-source cuboid geometry with hitboxes.
   - M416 gunshot, enemy attack blast, looping ship thruster hum, armor hit/ricochet, shield, warning pulse, victory/defeat cues.

## Non-Functional Targets
- Minimum Android: **API 24** (Android 7.0+)
- Target RAM: **2 GB+**, **30+ FPS** in Lite profile
- Split APK size budget: **`< 40 MB`** per ABI
- Zero mandatory internet, accounts, or monetization
