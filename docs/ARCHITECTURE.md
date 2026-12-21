# Architecture — Tabletop Siege (LightWars Lite Integration)

```text
Flutter UI Layer (lib/screens/)
  StartScreen ──► GameScreen (3-layer: Camera/Grid -> Flame 3D -> HUD + Pause/Safety)
              ├──► RoomScreen (LAN Create/Join/1v1 Duel, Alpha/Bravo, 1-tap Ready)
              ├──► DiagnosticsScreen (RAM, GLES, sensors, ARCore, Wi-Fi IPs, profile)
              ├──► SettingsScreen (Aim mode, blaster loadout, cover barriers, audio)
              └──► GameOverScreen

Services Layer (lib/services/)
  DeviceCapabilityManager ──► MethodChannel("siege/local") "deviceInfo" (MainActivity.kt)
  AimService (gyro + drag + auto fallback)
  TrackingManager (TRACKING / DEGRADED / LOST / RECOVERING)
  MarkerTracker (session-linked marker registry — seam for future AprilTag JNI)
  CameraService (low-res back camera, grid fallback)
  ClapService (optional >= 85 dB Noise Shield)
  Settings (shared prefs via MainActivity.kt)

Game Engine Layer (lib/game/)
  Simulation (30 Hz fixed clock, waves, cover occlusion, blaster damage)
  Referee (authoritative lag-compensated host validation with Position.modelName)
  ShipRenderer (zero-allocation 3D perspective software renderer)
  CoverManager (Level 2 stationary barrier occlusion)
  BlasterType (M416 Pulse, Viper Rail, Scatter Arc)
  model_geometry.dart + model_data.dart (synced with assets/models/siege.json)
  SiegeGame (Flame canvas + M416/combat/engine audio pools)

Network Layer (lib/network/)
  Discovery (UDP /24 subnet + 255.255.255.255 + host beacons + Android MulticastLock)
  Host (TCP anyIPv4 server, authoritative Simulation + Referee, 2–4 players)
  Client (TCP client, interpolation, reconnect tokens, RTT ping/pong)
  Protocol (bounded JSON-lines frames, strict schema validation)
```

## Key Design Boundary: Native Vision Seam
`lib/services/marker_tracker.dart` decouples marker ID validation, confidence decay, and occlusion timeouts from gameplay and networking. A future native C++/JNI AprilTag detector can feed observations into `MarkerTracker.observe(...)` without changing `Simulation`, `Host`, or `Client`.
