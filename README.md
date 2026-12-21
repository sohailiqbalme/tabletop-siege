# Tabletop Siege

Portrait camera and touch defense for Android 7+ (API 24). **Classic solo** runs offline. **Squad Defense** connects two to four phones on a trusted private network. Four-player support is experimental. See [acceptance results](docs/implementation_status.md) and [wire protocol](docs/protocol.md). Android package and device acceptance are pending.

## Play

- Choose **Settings & practice** to select Auto, Gyro, Touch or Gyro + touch. Set sensitivity (0.5–2×), vertical inversion, left-handed Fire, sound, vibration and graphics. Low graphics is the default. The practice timer starts after calibration.
- Tap **Play** for solo. Face a stationary object, tap **Set center** and fire at the practice drone. Swipe left to look right and down to look up. Hold Fire while dragging with another finger. Recenter affects only your own view. On a phone without a gyro, hold still and swipe. Turning alone cannot anchor targets. The shared arena uses virtual bearings and each preview is local.
- Solo starts with 100 HP. Clear 6, 8 and 10 enemies. Drones take one hit and tanks take three, worth 10 and 30 points. Shield freezes attackers for four seconds once per round. Optional clap activation uses the microphone only after opt-in. Restart from the results screen.

## Squad Defense

1. Connect all phones to the same private Wi-Fi or join the host's hotspot in Android settings. Mobile data can stay off. The transport is unencrypted. Anyone on an untrusted network might observe traffic including room codes. No accounts, public servers, shared video or voice.
2. Choose **Create room**, select the host's local IPv4 address and give friends the six digits. Guests select **Join room**, choose a listing or enter the IP, choose a call sign and enter the code. The host admits each guest.
3. Sit facing the same way. Each player chooses controls, taps **Test aim**, centers the same object, hits the practice drone and taps **Ready**. The host starts the countdown, locking the roster.
4. Triangles indicate scouts or flashing interceptors, squares indicate tanks and diamonds indicate the carrier. Follow the bearing strip and closest threat arrow. Hold Fire for up to three shots/s. Mark highlights the target for three seconds. A teammate hitting armor within two seconds breaks it for five points. Four hits from one player also work. During wave 3 break armor during the pulse warning to cancel the attack. Carrier armor returns in five seconds. Squad Shield blocks damage for four seconds once per match. Enemies still disappear on impact.
5. The host can reopen the lobby with **Rematch**. Test aim and ready up again. Leave with Android Back or **Leave**. Guest slots are reserved for 15 seconds after a dropped connection. The host pauses on app switch and resumes with a countdown. There is no host migration.

## Room Duel (2-4 players)

1. All phones on the same Wi-Fi or the host's hotspot. Host taps
   **Room Duel 2-4**, creates the room and shares the 6-digit code.
   Up to 3 friends tap **Join room**, enter the code, host admits them.
2. Every player wears or holds their marker tag on their body:
   host = tag #0, joiners = #1, #2, #3 (join order). Print the tags
   from the registration screen.
3. Everyone taps READY in the lobby, host taps START MATCH. All phones
   enter the duel arena with camera on.
4. Aim the crosshair at an enemy player's tag/body and FIRE. Body hit
   deals 10 damage, aiming above the tag centre (head zone) deals 25.
   Hide behind cover to block shots. When you are hit your screen
   flashes red at the edges, blurs and shakes, and your HP bar drops.
5. Last player alive wins the round; after a short countdown the next
   round starts with everyone back at 100 HP. First to 3 round wins
   wins the match.

## Permissions and troubleshooting

Camera is optional. Retry or open Android settings from calibration, or use the grid. The low-resolution preview has audio disabled. No frames are analyzed or recorded. Microphone denial leaves manual Shield available. Squad never starts clap detection. If motion samples stop, aim falls back to touch. Turning on Touch avoids sensor sampling entirely.

Target SDK 36 uses INTERNET for LAN sockets. Before moving to target 37, implement and test [ACCESS_LOCAL_NETWORK](https://developer.android.com/privacy-and-security/local-network-permission) at runtime. If discovery fails, allow UDP 42820 and TCP 42821 on the private network. Check the Wi-Fi address against the host display, disable network isolation or try a different private hotspot. Direct IP cannot bypass isolation. If a room is full or locked wait for the next lobby. After five bad codes wait 30 seconds.

## Build and verify

Use Flutter 3.50.3 and Dart 3.14.3 with Android command-line tools, platform tools and the SDK on PATH. Set ANDROID_HOME and JAVA_HOME. The app targets Java 17 bytecode. Local checks used JDK 17. The CI workflow uses JDK 21 for Android lint. The wrapper selects Gradle 9.5.0, AGP 9.3.1 and Kotlin 2.4.20. The lockfile requires Flutter ≥3.47 and Dart ≥3.13. The official material_ui package replaces deprecated Flutter Material imports. Settings use Android preferences through a platform channel. No networking framework is required.

The SDK owner must review and accept applicable licenses before installing missing packages. Allow space for the NDK and Gradle intermediates.

```sh
sdkmanager --licenses
sdkmanager "platform-tools" "platforms;android-36" "build-tools;36.0.0" "ndk;28.2.13676358"
flutter doctor -v
flutter pub get
flutter analyze
flutter test --reporter expanded
dart run tools/soak.dart 600
flutter build apk --debug
flutter build apk --release --split-per-abi
python3 tools/apk_report.py
flutter build apk --release --analyze-size --target-platform android-arm64
```

Use tools/android_aot.sh final for a separate release Flutter payload check. This excludes Android packaging and signing. For split APKs check build/app/outputs/flutter-apk/app-{armeabi-v7a,arm64-v8a,x86_64}-release.apk. The release build uses the local debug key for testing. Verify each with apksigner verify, check the merged permissions with apkanalyzer manifest print, and compare bytes with tools/apk_report.py --baseline pointing at the matching ABI baseline folder. Never publish debug-key builds. Preserve installed data on a signing conflict.

## Physical QA

Use adb devices -l and select each authorized Android phone with ANDROID_SERIAL. Use a test device, as Flutter tooling may replace an existing install. For release smoke use adb install -r on the matching split after checking the signing certificate. Stop on a mismatch.

```sh
flutter test integration_test -d "$ANDROID_SERIAL"
flutter run --profile -d "$ANDROID_SERIAL"
```

Collect the Siege frame and guest summaries on exit from combat and the room. Quit the profile session with q. Record device model, Android version, RAM, role, player count, camera, scenario, elapsed time and samples. Capture six threats, bright and dark scenes, a 2 GB host then guest, gyro signs, FOV crop, gyro-less touch, interruptions and permission recovery. On a second terminal use tools/memory.sh before, warm, ten-minutes and rematch-1 through rematch-5. Compare TOTAL PSS and live resource counts. Aim for ≥30 FPS, p95 frame interval ≤33.3 ms, average framed traffic below 20000 bytes/s per guest, p95 Fire confirmation below 150 ms, and each split below 40000000 bytes.

Repeat the last-HP race 20 times in each arrival order with mobile data off. Verify identical scores, one kill and one effect per phone. Try router Wi-Fi, hotspot owner as host, blocked discovery and reconnect inside and outside 15 seconds. Measure first launch separately from a new player's join-to-hit attempt (goal ≤30 seconds). Smoke test cold launch, offline solo win/loss, restart, preview, squad, rematch and exit on release.

## 60-second staged demo

Use a non-private scene with consenting participants. Recording is pending.

- 0–10 s — Show the private hotspot and disabled mobile data. Create and join.
- 10–20 s — Select Gyro and Touch. Center the same bottle.
- 20–35 s — Fire together at the scout and show both scores.
- 35–50 s — Mark a tank, break armor together and trigger Shield.
- 50–60 s — Cut to a staged carrier pulse cancellation and team results.
