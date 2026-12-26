#!/usr/bin/env bash
# Prueft, ob alle APKs denselben Versionscode haben.
#
# Nutzung: tool/ci/check_version_code.sh <code> <apk> [<apk> ...]
#
# Anlass: Mit --split-per-abi zaehlt Flutter zum Code jeder Teil-APK einen
# Tausender je Prozessortyp dazu. Android nimmt aber kein Update mit
# kleinerem Code an: Wer einmal die kleine APK hat, koennte die fuer alle
# Geraete nie mehr darueber installieren. build.gradle.kts gleicht das aus.
set -euo pipefail

expect="${1:?Versionscode angeben}"
shift

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
aapt2="$(ls -d "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -n 1)"
if [ -z "$aapt2" ]; then
  echo "::error::Kein aapt2 unter $sdk/build-tools."
  exit 1
fi

for apk in "$@"; do
  badging="$("$aapt2" dump badging "$apk")"
  code="$(sed -n "s/^package:.* versionCode='\([0-9]*\)'.*/\1/p" <<<"$badging")"
  if [ "$code" != "$expect" ]; then
    echo "::error::$apk hat den Versionscode $code statt $expect."
    exit 1
  fi
  echo "$apk: Versionscode $code"
done
