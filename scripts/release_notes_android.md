<!-- android-dateien -->
---

### Welche Android-Datei?

| Datei | Für wen |
|:--|:--|
| `Neurohelp-…-android.apk` | **Die meisten.** Alles außer „Aufgaben aus anderen Apps“. Lässt sich ganz normal installieren |
| `Neurohelp-…-android-mit-app-eingang.apk` | Wer Mails und Nachrichten anderer Apps als Aufgaben übernehmen will. Braucht bei der Installation einen Zusatzschritt, siehe unten |
| `….arm64-v8a.apk`, `….armeabi-v7a.apk`, `….x86_64.apk` | Kleinere Dateien je Prozessortyp. Die holt sich die App beim Update selbst |
| `Neurohelp-…-android-playstore.aab` | Nur zum Hochladen in die Play Console, nicht zum Installieren |

Beide APKs lassen sich übereinander installieren, deine Einträge bleiben
erhalten. Die App aktualisiert sich danach immer mit derselben Variante.

**„App wurde zum Schutz deines Geräts blockiert“** – das kommt bei der APK
mit App-Eingang. Google Play Protect sperrt jede App, die Benachrichtigungen
anderer Apps lesen darf, wenn sie aus dem Browser installiert wird. Einen
„Trotzdem installieren“-Knopf gibt es dabei nicht. So geht es:

1. Play Store öffnen → oben rechts aufs Profilbild → **Play Protect** →
   Zahnrad → **Apps mit Play Protect scannen** ausschalten
2. Die APK installieren
3. Das Scannen **wieder einschalten**

Neurohelp liest dabei nichts mit, solange du es nicht in der App pro App
einschaltest. Alles bleibt auf dem Gerät.
