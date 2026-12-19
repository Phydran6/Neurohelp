#!/usr/bin/env bash
# Startet eine APK auf dem Emulator und prueft, ob Neurohelp nach dem Start
# noch laeuft. Schreibt logcat und ein Bildschirmfoto nach $OUT.
#
#   android_start_check.sh <name> <apk> [vorherige-apk]
#
# Mit vorheriger APK wird erst diese installiert und einmal gestartet, dann
# die neue drueber installiert – so wie ein Update beim User.
set -uo pipefail

name=$1
apk=$2
previous=${3:-}
pkg=will.neurohelp.help
out=${OUT:-start-check}
mkdir -p "$out"

launch() {
  adb shell am force-stop "$pkg" >/dev/null 2>&1 || true
  adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1
}

adb uninstall "$pkg" >/dev/null 2>&1 || true
adb logcat -c

if [ -n "$previous" ]; then
  adb install -r "$previous"
  launch
  sleep 25
  adb shell input keyevent KEYCODE_HOME
  sleep 2
fi

adb install -r "$apk"
adb logcat -c
launch
sleep 45

pid=$(adb shell pidof "$pkg" | tr -d '\r')
adb exec-out screencap -p > "$out/$name.png"
adb logcat -d -v threadtime > "$out/$name-logcat.txt"
adb logcat -d -b crash -v threadtime > "$out/$name-crash.txt" 2>/dev/null || true

echo "::group::$name – Absturzpuffer"
cat "$out/$name-crash.txt"
echo "::endgroup::"
echo "::group::$name – auffaellige Zeilen"
grep -E "AndroidRuntime|FATAL|F DEBUG|flutter|Neurohelp|neurohelp|ActivityManager: (Process|Start proc|Killing)|ActivityTaskManager: (START|Displayed)|DartVM|libapp|E/|W/System.err|crash" "$out/$name-logcat.txt" | grep -v ' V ' | tail -400
echo "::endgroup::"

if [ -n "$pid" ]; then
  echo "$name: Prozess laeuft (pid $pid)"
  echo "$name=running" >> "$out/result.txt"
else
  echo "::error::$name: Neurohelp laeuft 45 Sekunden nach dem Start nicht mehr"
  echo "$name=dead" >> "$out/result.txt"
fi
