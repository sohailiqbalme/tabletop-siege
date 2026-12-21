#!/bin/sh
# Run once per checkpoint. Select a device with ANDROID_SERIAL.
set -eu
case "${1:-}" in
  before|warm|ten-minutes|rematch-[1-5]) ;;
  *) echo 'Specify before, warm, ten-minutes or rematch-1 through rematch-5' >&2; exit 2 ;;
esac
mkdir -p build/qa
adb shell dumpsys meminfo com.tabletopsiege.tabletop_siege > "build/qa/$1.txt"
grep 'TOTAL' "build/qa/$1.txt"
