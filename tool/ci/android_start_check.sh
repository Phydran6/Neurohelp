#!/usr/bin/env bash
# Installiert eine APK auf dem laufenden Emulator, startet Neurohelp und
# prueft, ob die App den Start ueberlebt.
#
#   android_start_check.sh <name> <apk>
#
# Anlass: 0.3.0 und 0.3.1 stuerzten im Release-Build sofort beim Start ab
# (R8 hatte einen Konstruktor entfernt, den WorkManager braucht). Kein
# Unit-Test und kein Debug-Build hat das gesehen – nur ein echter Start des
# Release-Builds zeigt es. logcat und ein Bildschirmfoto landen in $OUT.
set -uo pipefail

name=$1
apk=$2
pkg=will.neurohelp.help
out=${OUT:-start-check}
wait_seconds=${WAIT_SECONDS:-40}
mkdir -p "$out"

# Kurz nach dem Hochfahren ist der Emulator noch sehr beschaeftigt. Erst
# warten, bis Ruhe ist – sonst misst der Check die Last des Emulators.
sleep "${SETTLE_SECONDS:-30}"

adb uninstall "$pkg" >/dev/null 2>&1 || true
adb install -r "$apk" || { echo "::error::$name: APK liess sich nicht installieren"; exit 1; }
adb logcat -c
adb logcat -b crash -c 2>/dev/null || true

adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null
sleep "$wait_seconds"

adb exec-out screencap -p > "$out/$name.png"
adb logcat -d -v threadtime > "$out/$name-logcat.txt"
adb logcat -d -b crash -v threadtime > "$out/$name-crash.txt" 2>/dev/null || true

failed=0

# Ein Absturz im Java/Kotlin-Teil oder im Flutter-Kern. Zaehlt auch, wenn
# Android den Prozess danach von selbst wieder hochgefahren hat.
if grep -q "Process: $pkg" "$out/$name-crash.txt" "$out/$name-logcat.txt"; then
  echo "::error::$name: Neurohelp ist beim Start abgestuerzt"
  failed=1
fi
if [ -z "$(adb shell pidof "$pkg" | tr -d '\r')" ]; then
  echo "::error::$name: Neurohelp laeuft ${wait_seconds} Sekunden nach dem Start nicht mehr"
  failed=1
fi
# Der Fehlerbildschirm aus lib/app/startup.dart. Flutter zeigt seine Texte
# der Bedienungshilfe, und darueber liest uiautomator sie.
adb shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 &&
  adb pull /sdcard/window.xml "$out/$name-window.xml" >/dev/null 2>&1
if grep -q "kommt gerade nicht in Gang" "$out/$name-window.xml" 2>/dev/null; then
  echo "::error::$name: Der Start ist im Dart-Teil gescheitert (Fehlerbildschirm)"
  failed=1
  # „Details“ aufklappen und den Fehlertext ins Log schreiben – ohne ihn
  # bleibt nur das Bildschirmfoto.
  center=$(python3 - "$out/$name-window.xml" <<'PY'
import re, sys
xml = open(sys.argv[1], encoding="utf-8").read()
for node in re.findall(r"<node [^>]*>", xml):
    if 'content-desc="Details' in node:
        x1, y1, x2, y2 = map(int, re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', node).groups())
        print((x1 + x2) // 2, (y1 + y2) // 2)
        break
PY
)
  if [ -n "$center" ]; then
    adb shell input tap $center
    sleep 3
    adb exec-out screencap -p > "$out/$name-details.png"
    adb shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 &&
      adb pull /sdcard/window.xml "$out/$name-details.xml" >/dev/null 2>&1
    echo "::group::$name – Details vom Fehlerbildschirm"
    python3 - "$out/$name-details.xml" <<'PY'
import html, re, sys
xml = open(sys.argv[1], encoding="utf-8").read()
for value in re.findall(r'(?:text|content-desc)="([^"]+)"', xml):
    print(html.unescape(value))
PY
    echo "::endgroup::"
  fi
fi

# Eine Einstellungsaenderung darf die Activity nicht neu aufbauen (siehe
# configChanges im Manifest). Fett gedruckte Schrift steht stellvertretend
# fuer alle: Sie fehlte im Flutter-Standard.
if [ "$failed" -eq 0 ]; then
  pid_before=$(adb shell pidof "$pkg" | tr -d '\r')
  adb logcat -c
  adb shell settings put secure font_weight_adjustment 300
  sleep 5
  adb shell settings put secure font_weight_adjustment 0
  sleep 5
  adb logcat -d -v threadtime > "$out/$name-config-logcat.txt"
  if grep -q "relaunch.*$pkg" "$out/$name-config-logcat.txt"; then
    echo "::error::$name: Android hat die Activity nach einer Einstellungsaenderung neu aufgebaut"
    failed=1
  fi
  if [ "$(adb shell pidof "$pkg" | tr -d '\r')" != "$pid_before" ]; then
    echo "::error::$name: Neurohelp hat eine Einstellungsaenderung nicht ueberlebt"
    failed=1
  fi
fi

if [ "$failed" -ne 0 ]; then
  echo "::group::$name – Absturz"
  cat "$out/$name-crash.txt"
  grep -E "AndroidRuntime|FATAL|F DEBUG|E flutter" "$out/$name-logcat.txt" | tail -200
  echo "::endgroup::"
  exit 1
fi

echo "$name: Neurohelp laeuft nach ${wait_seconds} Sekunden"
