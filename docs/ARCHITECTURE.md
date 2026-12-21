# Architecture — Tabletop Siege (LightWars Lite Integration)

```text
Flutter UI Layer (lib/screens/)
  StartScreen ──► GameScreen (3-layer: Camera/Grid -> Flame 3D -> HUD + Pause/Safety)
              ├──► MarkerArScreen (Live CameraX Texture + AprilTag quads + Energy/Reload + Results/Rematch)
              ├──► RegistrationScreen (Consenting player ID, tag36h11 preview, Alpha/Bravo, session roster)
              ├──► ArenaCalibrationScreen (Origin anchor #10, quality meter, Level 2 cover editor)
              ├──► RoomScreen (LAN Create/Join/1v1 Duel, Alpha/Bravo, 1-tap Ready, Register/Calibrate links)
              ├──► DiagnosticsScreen (RAM, GLES, sensors, ARCore, Wi-Fi IPs, profile)
              ├──► SettingsScreen (Aim, blaster, mode, volumes, mute, detection FPS, battery saver, reset)
              └──► GameOverScreen

Android Native Layer (android/app/src/main/)
  MainActivity.kt ──► MethodChannel("siege/local"): read, save, multicast, deviceInfo
  NativeVisionController.kt ──► MethodChannel("siege/vision") + EventChannel("siege/vision_events")
                              ► CameraX Preview -> Flutter SurfaceTexture (zero raw frames to Dart!)
                              ► CameraX ImageAnalysis (YUV_420_888 Y-plane, 640x480, KEEP_ONLY_LATEST)
                              ► AprilTag v3.4.2 C/JNI (libapriltag_jni.so, tag36h11, reusable scratch buffer)

Services Layer (lib/services/)
  NativeVisionService (orientation transform, dedup, stale reject, adaptive FPS -> MarkerTracker + TrackingManager)
  RegistrationRegistry (unique session IDs, unique marker ownership, team, expiry, reassignment)
  DeviceCapabilityManager (LITE / STANDARD / ADVANCED profiles)
  AimService (gyro + drag + auto fallback)
  TrackingManager (TRACKING / DEGRADED / LOST / RECOVERING)
  MarkerTracker (session-linked marker registry, unknown-ID rejection)
  CameraService (low-res back camera, grid fallback)
  ClapService (optional >= 85 dB Noise Shield)
  Settings (volumes, mute, detection FPS, battery saver, camera resolution, reset defaults)

Game Engine Layer (lib/game/)
  GameMode (Solo 3-Wave, Training, Camera AR Duel, FFA, Team Battle, Squad Defense, Elimination, Drone Survival)
  SharedArenaConfig (common anchor origin, yaw/pitch/scale transform, obstacle list, JSON serialization)
  CoverManager (Level 1 visibilityLost vs Level 2 occludedByCover, add/edit/remove)
  BlasterType (M416 Pulse, Viper Rail, Scatter Arc — energy, reload, cooldown, damage)
  Simulation + Referee (30 Hz fixed clock, lag-compensated modelName parity, cover blocking)
  ShipRenderer (zero-allocation 3D perspective software renderer)
  SiegeGame (Flame canvas + M416/combat/engine audio pools respecting Settings volume)

Assets
  assets/markers/tag36h11_{0,1,2,3,10,20,21}.png (generated directly from vendored tag36h11.c)
  assets/models/siege.json (synced with lib/game/model_data.dart)
  assets/audio/ (fire.wav M416, hit.wav, enemy_attack.wav, enemy_move.wav, game_over.wav, siege/*.wav)
  assets/images/ (3D-rendered drone.png, tank.png, crosshair.png, explosion.png)
```

## Privacy & Data Flow
- Raw camera frames stay 100% native inside CameraX/JNI memory and never cross Flutter Platform Channels or the network.
- No facial recognition, biometric identification, or persistent tracking of non-consenting people.
- Printable markers (`assets/markers/`) use the open-source BSD-2-Clause AprilTag `tag36h11` family.
