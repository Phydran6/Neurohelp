#!/usr/bin/env bash
# Prueft, ob eine APK den Benachrichtigungs-Zugriff fuer "Aufgaben aus
# anderen Apps" mitbringt (docs/APP-EINGANG.md).
#
# Nutzung: tool/ci/check_app_input.sh with|without <apk>
#
# Anlass: Play Protect sperrt jede App mit diesem Zugriff, die aus dem
# Browser installiert wird. Rutscht er versehentlich in die Standard-APK,
# laesst sich Neurohelp von GitHub nicht mehr installieren - und das merkt
# kein Test, nur der Mensch mit dem Handy.
set -euo pipefail

expect="${1:?with oder without angeben}"
apk="${2:?Pfad zur APK angeben}"

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$sdk" ]; then
  echo "::error::ANDROID_HOME ist nicht gesetzt – aapt2 nicht zu finden."
  exit 1
fi
aapt2="$(ls -d "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -n 1)"
if [ -z "$aapt2" ]; then
  echo "::error::Kein aapt2 unter $sdk/build-tools."
  exit 1
fi

manifest="$("$aapt2" dump xmltree --file AndroidManifest.xml "$apk")"
if grep -q "BIND_NOTIFICATION_LISTENER_SERVICE" <<<"$manifest"; then
  found=with
else
  found=without
fi

if [ "$found" != "$expect" ]; then
  if [ "$expect" = without ]; then
    echo "::error::$apk enthält den Benachrichtigungs-Zugriff. Play Protect sperrt diese APK bei der Installation aus dem Browser."
  else
    echo "::error::$apk enthält den Benachrichtigungs-Zugriff nicht. „Aufgaben aus anderen Apps“ fehlt in dieser APK."
  fi
  exit 1
fi
echo "$apk: Benachrichtigungs-Zugriff $([ "$found" = with ] && echo vorhanden || echo nicht enthalten) – wie erwartet."
