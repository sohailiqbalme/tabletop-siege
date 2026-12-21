# Implementation and acceptance

## A · Baseline

Clean starting revision b4445a4. No lockfile, wrapper launchers or jar. Initially 10 GiB free. Flutter, Dart and adb missing (127), system java stub failed (1). Installed a separate local toolchain. minSdk 24, debug key for release, application ID com.tabletopsiege.tabletop_siege.

- PASS Flutter 3.50.3 (493b58a7f9), Dart 3.14.3, Corretto 17.0.21.1, Gradle 9.5.0 via restored official wrapper (jar SHA-256 matches Gradle checksum, binary distribution). Project AGP 9.3.1 and Kotlin plugin 2.4.20 match this Flutter template. Gradle's embedded Kotlin is 2.3.20. Flutter compile/target 36, NDK 28.2.13676358.
- BLOCKED Android runtime. Platform tools 37.0.3, adb devices -l empty. License acceptance reserved for owner. No Android platforms, build tools or emulator installed. Keep debug signing for local release. No device results or APK budget inferred from Flutter payload sizes.
- PASS flutter pub get, flutter doctor -v (exit 0 with SDK warnings), flutter devices (desktop and browser only), initial flutter test --reporter expanded 27/27 including new classic regression. First flutter analyze exit 1 for five Material import deprecations. Updated to Flutter template dependency material_ui 1.14.0. Resolved minima Dart 3.13 and Flutter 3.47. No new native plugin. Local Android library Gradle files report minSdk 16–24 including sensors_plus 6.1.2 (19, compile 34, Java 17), CameraX (23) and lifecycle (24). Native resolution still requires SDK.
- PASS corrected analyze (0), focused campaign (1/1), full regression 27/27, diff check. Captured old Flutter release app.so (v7a/arm64/x64) 5797520/5573112/5703992 bytes before Material change. Initial separate assemble required AndroidArchs for native asset bundling. Phone classic smoke BLOCKED. Next B.
- BLOCKED both flutter build apk --debug and --release --split-per-abi exited 1 at :app configuration with LicenceNotAcceptedException for ndk;28.2.13676358. PASS corrected tools/android_aot.sh baseline on frozen post-fix source. v7a/arm64/x64 app.so bytes 5838912/5585560/5714816 (+41392/+12448/+10824 vs original). This measures the Dart portion only.

## B · Controls and simulation

PASS flutter test test/controls_test.dart 5/5, full 32/32. Pure 30 Hz clock, campaign win/loss and freeze, exact inclusive ellipse (updated old strict boundary expectation per spec), sample timestamps, denied camera/mic, delayed and silent streams, local preferences, touch, calibration and 20 s drill. BLOCKED real sensors, preview, touch completion and lifecycle on phones. Next direct TCP.

## C · Direct TCP then discovery

PASS focused socket suite 4/4, expanded 38/38 after repairing a room list syntax error. UDP loopback entry omitted code, forced discovery bind failure left manual TCP working. 40 last-HP races (20 per order), one kill per participant. Seven copied ticks, bounded lines, ordered event queue, approval, timed reservations, roster lock and IP fallback. Physical two-phone race and router behavior BLOCKED. Next full squad waves and UI.

## D · Full match

PASS 14/14 focused squad and socket checks, 1/1 combat widget, 47/47 full suite and analyze. Fixed a test fixture’s inferred Arena type. Waves, carrier, armor windows, mark and shield expiry, mixed-role assists, HUD, results and roster rematch. Narrow 320×600 layout, 1.8× text on light and dark backgrounds, mirrored drag + Fire. BLOCKED physical controls and new-player 30-second observation. Next four-peer soak.

## E · Four-way loopback

PASS dart run tools/soak.dart 600 (exit 0). See loopback.txt for per-guest bytes, timings and six completed wins across 600.008 s. 17379 state comparisons, three sockets per round, 1953 accepted shots, 41 ms p95, no rejects or timeouts. Combined average 3593.9–3698.2 B/s, peak 7225. Desktop Dart process RSS at round ends peaked at 188600320 bytes and changed by −102813696 bytes from first to sixth. This includes all four endpoints and the test driver. No claim about Android RAM. Added validation and avoided widget rebuilds for shot replies during this soak. PASS focused tests 11/11 after changes, including resume countdown delivery, stale messages, slow reader and port reuse. Hardware gates BLOCKED. Four players experimental.
Full regression 52/52, analyze 0. Next F final gates.

## F · Packaging and handoff

- PASS flutter pub get (0), flutter analyze (0 after correcting brace lints exposed by formatting), flutter test --reporter expanded (0, 52 passed, none skipped), git diff --check (0). Added integration_test/solo_test.dart. A second short loopback after validation changes matched 267 states over 12 seconds.
- BLOCKED flutter build apk --debug, flutter build apk --release --split-per-abi and flutter build apk --release --analyze-size --target-platform android-arm64 each exited 1 on the NDK license. No merged release manifest, APK comparison, signing verification or install for these changes. The three existing APK files appeared independently mid-session. Checksums unchanged across final attempts. Do not use them as this build.
- NOT RUN device integration, interactive profile, release smoke and recording. No authorized Android endpoint or emulator. Hardware sign-off includes four-device convergence, private Wi-Fi/hotspot, permissions and revocation, Android preferences, app switching, gyro signs, camera crop, bright/dark readability, audio lifecycle, onboarding and 2 GB frame and memory targets. See README for setup, measurements and demo script.
- Next the SDK owner can review licenses and install build tools, platform 36 and NDK 28.2.13676358. Ensure adequate free space for native intermediates. Run the documented gates on authorized phones. Do not distribute the debug-signed test build.

### Flutter payload evidence

PASS flutter assemble debug_android_application and tools/android_aot.sh final, both exit 0. The release files below are unstripped ELF app.so libraries with debug information. Same Flutter toolchain, same flags, decimal MB. APK and signing measurements remain BLOCKED.

| ABI | Baseline bytes (MB) | Final bytes (MB) | Delta bytes |
|---|---:|---:|---:|
| armeabi-v7a | 5838912 (5.838912) | 8943028 (8.943028) | +3104116 |
| arm64-v8a | 5585560 (5.585560) | 8741320 (8.741320) | +3155760 |
| x86_64 | 5714816 (5.714816) | 8870752 (8.870752) | +3155936 |

Only the original four images and three audio clips appear under the release game assets. No QA fixtures or recordings. Source manifest permissions and optional features checked. Android platform install and merged manifest still pending.
