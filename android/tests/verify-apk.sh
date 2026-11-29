#!/usr/bin/env bash
set -euo pipefail
apk="$(realpath "$1")"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:?Missing Android SDK path}}"
tools="$sdk/build-tools/36.0.0"
"$tools/apksigner" verify --verbose "$apk"
"$tools/zipalign" -c -P 16 -v 4 "$apk"
readelf="$sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
for abi in arm64-v8a armeabi-v7a x86_64; do
  unzip -p "$apk" "lib/$abi/libdyna.so" > "$scratch/libdyna.so"
  segments="$("$readelf" -lW "$scratch/libdyna.so" | awk '$1 == "LOAD" { print $NF }')"
  test -n "$segments"
  while read -r alignment; do
    (( alignment >= 16384 ))
  done <<< "$segments"

done
if unzip -Z1 "$apk" | rg -i '\.(exe|com|zip)$'; then
  echo 'Found DOS program or archive inside the app APK' >&2
  exit 1
fi
