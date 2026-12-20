#!/usr/bin/env bash
# Nur Diagnose: startet Neurohelp frisch installiert und erzwingt nach
# <delay> Sekunden einen Neuaufbau der Activity (Schriftstaerke ist keine
# der configChanges). Danach: Laeuft die App, oder zeigt sie den
# Fehlerbildschirm?
set -uo pipefail
name=$1; apk=$2; delay=$3
pkg=will.neurohelp.help
out=${OUT:-diag}
mkdir -p "$out"
adb uninstall "$pkg" >/dev/null 2>&1 || true
adb install -r "$apk" >/dev/null
adb shell settings put secure font_weight_adjustment 0
adb logcat -c
adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null
sleep "$delay"
adb shell settings put secure font_weight_adjustment 300
sleep 40
adb shell settings put secure font_weight_adjustment 0
adb logcat -d -v threadtime > "$out/$name-logcat.txt"
adb shell uiautomator dump /sdcard/w.xml >/dev/null 2>&1 && adb pull /sdcard/w.xml "$out/$name.xml" >/dev/null 2>&1
adb exec-out screencap -p > "$out/$name.png"
state=unbekannt
grep -q "Warst du schon mal hier" "$out/$name.xml" 2>/dev/null && state=ok
grep -q "kommt gerade nicht in Gang" "$out/$name.xml" 2>/dev/null && state=FEHLERBILDSCHIRM
relaunch=$(grep -c "relaunch: Window.*neurohelp" "$out/$name-logcat.txt")
echo "### $name (Neuaufbau nach ${delay}s): $state, relaunch-Zeilen: $relaunch"
grep -E "NH-TRACE|AndroidRuntime|E flutter|relaunch|Displayed will.neurohelp" "$out/$name-logcat.txt" | cut -c1-220
