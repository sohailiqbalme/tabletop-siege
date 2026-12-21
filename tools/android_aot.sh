#!/bin/sh
# Compile just the Flutter release payload. This is not an installable APK.
set -eu
output="build/aot-${1:-check}"
flutter assemble --output="$output" -dTargetPlatform=android -dBuildMode=release \
  -dAndroidArchs="android-arm android-arm64 android-x64" -dMinSdkVersion=24 -dTargetFile=lib/main.dart -dTreeShakeIcons=true \
  android_aot_bundle_release_android-arm \
  android_aot_bundle_release_android-arm64 \
  android_aot_bundle_release_android-x64
wc -c "$output"/*/app.so
