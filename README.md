# Tabletop Siege

Lightweight **AR-Lite** defense game built with Flutter & Flame for low-end Android phones (API 24+, 2 GB RAM+, offline, no ARCore or 3D models).

## Architecture Summary

```text
lib/
  main.dart                    # Portrait lock, dark tactical theme, named routes
  screens/
    start_screen.dart          # Title, 1-line how-to-play, control mode badge, PLAY button
    game_screen.dart           # 3-layer Stack: [1] CameraPreview/Grid -> [2] Flame -> [3] HUD
    game_over_screen.dart      # Victory/Defeat summary, score, wave reached, Restart & Home
  game/
    siege_game.dart            # Transparent FlameGame, pooled enemies & explosions, fire/shield logic
    enemy.dart                 # Reusable Enemy entity (Drone / Tank), pooling reset(), projection
    wave_manager.dart          # 3-wave progression, max 6 active cap, speed scaling, win state
  services/
    camera_service.dart        # Low-res rear camera (medium fallback), enableAudio: false, lifecycle
    aim_service.dart           # Gyro (gameInterval) + horizontal drag fallback + recenter()
    clap_service.dart          # NoiseMeter clap shield (>= 85 dB, 1x/round, silent mic denial)
assets/
  images/                      # 256x256 transparent PNGs (drone, tank, crosshair, explosion)
  audio/                       # Mono 16-bit PCM WAVs (fire, hit, game_over)
tools/
  generate_assets.py           # Zero-dependency stdlib asset & launcher icon generator
test/
  aim_math_test.dart           # Angle wrapping, FOV projection, hit zone, drag/gyro/clap math
  wave_manager_test.dart       # Wave progression, speed scaling, max-6 cap, reset
  enemy_logic_test.dart        # HP, damage, scoring, pooling reset, off-screen checks
  widget_test.dart             # StartScreen, GameOverScreen, GameHudOverlay tests
```

## Key Engineering Decisions

- **Project root layout:** Created directly inside the workspace root (`lib/`, `android/`, `assets/`, `test/`) rather than nested in an extra `tabletop_siege/` subfolder.
- **Self-contained assets:** Generated via `tools/generate_assets.py` using only Python stdlib (`struct`, `zlib`, `wave`, `math`) with 2x supersampled anti-aliasing. Also generates Android `mipmap-*` launcher icons.
- **No deprecation churn:** Uses explicit `Color(0xAARRGGBB)` / `Color.fromARGB(...)` instead of `withOpacity`/`withValues`, keeping compatibility across Flutter 3.24+ through current releases with zero analyzer warnings.
- **Zero-allocation loop:** `SiegeGame` pre-allocates 6 `Enemy` slots, 8 explosion slots, draw-order index array, `Paint` instances, and `Path` scratch objects. No heap allocations inside `update()` or `render()` except immutable `GameHudState` emissions on discrete value changes.
- **Noise Shield behavior:** Freezes approaching threats and blocks base damage for `4.0` seconds (1x per round). Triggered either by a loud clap (`maxDecibel >= 85 dB`) or the manual **SHIELD** HUD button.
- **Fallback-first design:**
  - Camera denied/unavailable -> dark tactical grid arena, 100% playable.
  - Gyroscope missing/error -> automatic fallback to `DRAG` mode; horizontal drag works in both modes. Also auto-falls back if no gyro sample arrives within 2 seconds.
  - Microphone denied/error -> clap listener disables silently; manual **SHIELD** button remains usable.
- **Opening shot tuning:** The first Drone in Wave 1 spawns within `±16°` of center so a first-time player understands aiming and lands a hit within 5 seconds.
- **Android release config:** `minSdk = 24`, Java/Kotlin target `17`, `isMinifyEnabled = true`, `isShrinkResources = true`, portrait lock, all hardware `<uses-feature>` marked `required="false"`. Note: release `signingConfig` currently points to `debug` for local APK testing; configure a release keystore before Play Store publication.

## Commands

Regenerate assets (optional):
```bash
python3 tools/generate_assets.py
```

Fetch dependencies, analyze, test, and build split release APKs:
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

Check APK sizes (target `< 40 MB` per ABI):
```bash
ls -lh build/app/outputs/flutter-apk/
```

Profile on a connected Android device:
```bash
flutter run --profile
```

## 60-Second Demo Script

> *"AR fun on a cheap phone, with no internet."*

1. **0–10s (Start):** Launch **Tabletop Siege** in airplane mode. Point out the instant load, crisp tactical UI, and `GYRO` indicator. Tap **PLAY**.
2. **10–25s (Aim & Fire):** Rotate the phone toward the opening orange **Drone** near center and tap **FIRE** to trigger the burst sprite and crisp SFX. Turn toward the edge arrow to locate an approaching **Tank** and hit it 3 times to watch its HP bar drop.
3. **25–40s (Fallback):** Tap the `GYRO` badge to switch to `DRAG` mode and pan across the arena with one thumb. Tap **RECENTER** to snap heading back to `0°`.
4. **40–55s (Noise Shield):** Clap loudly (or tap **SHIELD** in a noisy room) to activate the 4-second freeze shield once per round.
5. **55–60s (Finish):** Show the Victory/Game Over summary with wave reached, final score, and instant **RESTART**.

## On-Device QA Checklist

- [ ] **Low-end phone (2 GB RAM, Android 7.0+):** Smooth 30+ FPS during Wave 3 with 6 active enemies.
- [ ] **Bright & dark rooms:** Reticle halo and dark-outlined sprites stay clearly readable over both bright walls and dim lighting.
- [ ] **Camera permission denied:** Clean dark tactical grid appears; game remains 100% playable with no crash.
- [ ] **Microphone permission denied:** Clap listener disables silently; manual **SHIELD** button still works once per round.
- [ ] **Phone call / app switch interruption:** Camera, gyroscope, mic, and game loop pause cleanly on `inactive`/`paused` and recover on `resumed`.
- [ ] **No-gyroscope device / DRAG fallback:** App switches cleanly to `DRAG` mode and responds smoothly to horizontal swipe gestures.
- [ ] **APK size check:** Verify each ABI APK in `build/app/outputs/flutter-apk/` is `< 40 MB`.
- [ ] **FOV tuning:** Adjust `cameraFovDegrees` (`60.0` default) in `lib/services/aim_service.dart` after real-device testing if enemies feel too fast/slow to track against the camera feed.
