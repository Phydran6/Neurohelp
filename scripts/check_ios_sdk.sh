#!/usr/bin/env bash
# Prueft, ob der Runner mit einem ausreichend neuen iOS-SDK baut.
#
# Apple nimmt ab April 2027 nur noch Builds mit dem iOS-27-SDK an (ITMS-90725).
# Vorher kommt der Upload zwar durch, aber mit einer Warnmail. Welches SDK
# gilt, entscheidet das voreingestellte Xcode des Runners – und das wechselt
# GitHub ohne Ankuendigung. Deshalb hier pruefen, bevor 20 Minuten gebaut wird.
#
# Aufruf: bash scripts/check_ios_sdk.sh [Mindest-Hauptversion, Standard 27]
set -uo pipefail

min="${1:-27}"

xcode=$(xcodebuild -version 2>/dev/null | head -n1)
sdk=$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null)

if [ -z "$sdk" ]; then
  echo "::error::Kein iOS-SDK gefunden. Laeuft der Job auf einem Mac mit Xcode?"
  exit 1
fi

echo "$xcode, iOS-SDK $sdk"

major="${sdk%%.*}"
if [ "$major" -lt "$min" ]; then
  echo "::error::iOS-SDK $sdk ist zu alt, Apple verlangt mindestens $min (ITMS-90725). Runner-Label in der Workflow-Datei pruefen (runs-on: xcode-$min)."
  exit 1
fi
