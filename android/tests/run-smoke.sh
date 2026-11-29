#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p test-output
health_pid=
finish() {
  if [[ -n "$health_pid" ]]; then
    kill "$health_pid" 2>/dev/null || true
    wait "$health_pid" 2>/dev/null || true
  fi
  adb logcat -d > test-output/logcat.txt
}
trap finish EXIT
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell pm clear com.martinchyla13.dynablaster
adb shell svc power stayon true
adb shell settings put system screen_off_timeout 2147483647
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell settings put global device_provisioned 1
adb shell settings put secure user_setup_complete 1
adb shell wm dismiss-keyguard
adb logcat -c
adb logcat -v threadtime -s DynaHealth DynaAudio DynaSmoke DynaDOS AndroidRuntime > test-output/health.txt &
health_pid=$!
adb shell getprop ro.build.version.sdk | tr -d '\r' | grep -x 36
adb shell am instrument -w -r \
  -e stressMs "${DYNA_STRESS_MS:-0}" \
  com.martinchyla13.dynablaster.test/com.martinchyla13.dynablaster.DosSmoke |
  tee test-output/instrumentation.txt
grep -F 'Dyna Blaster Android smoke test: PASS' test-output/instrumentation.txt
