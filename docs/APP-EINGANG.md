# App-Eingang: Aufgaben aus anderen Apps

Nur Android. Neurohelp kann Benachrichtigungen anderer Apps mitlesen und
daraus Aufgaben machen – pro App einstellbar.

Auf GitHub gibt es das nur in der **APK mit App-Eingang**
(`Neurohelp-…-android-mit-app-eingang.apk`), siehe
[Zwei APKs](#zwei-apks-play-protect). Das Bundle für Google Play hat es
immer.

## Pro App drei Stufen

Einstellungen → **Am Telefon** → **Aufgaben aus anderen Apps**:

| Stufe | Was passiert |
|---|---|
| **Aus** (Standard für jede App) | Nichts wird gespeichert |
| **Vorschlagen** | Die Meldung erscheint oben in „Aufgabe zerlegen" als Vorschlag. Antippen macht eine Aufgabe daraus, Wegwischen verwirft sie |
| **Immer als Aufgabe** | Jede Meldung wird beim nächsten Öffnen der Aufgaben still zur Aufgabe |

Damit wird z. B. jede Mail oder jede WhatsApp-Nachricht zur Aufgabe, ohne
dass man sie abtippen muss. Der volle Text landet als Notiz in der Historie
der Aufgabe.

## Zurück in die App

Eine Aufgabe aus einer Benachrichtigung weiß, aus welcher App sie kam (der
Paketname steht im Protokoll des Vorgangs). Beim Zerlegen, im Fokus-Modus und
nach dem letzten Schritt gibt es deshalb einen Knopf „Gmail öffnen“.

- Er springt **zur Nachricht selbst**, wie ein Tipp auf die Benachrichtigung.
  Das geht auch, wenn sie schon weggewischt ist
- Der Sprung (`PendingIntent`) lässt sich nicht speichern, er lebt nur im
  Arbeitsspeicher (`NotificationLinks.kt`, höchstens 200). Nach einem
  Neustart kommen nur die zurück, deren Benachrichtigung noch in der Leiste
  steht. Sonst öffnet der Knopf **die App**
- Wohin der Sprung führt, bestimmt die andere App. Manche öffnen nur ihre
  Übersicht oder immer die neueste Nachricht
- Aufgaben aus Versionen vor diesem Knopf kennen nur die App
- Ist die App nicht installiert, fehlt der Knopf. Dasselbe gilt für selbst
  angelegte Aufgaben

## Wie die App mitliest

Android erlaubt das nur über einen **Benachrichtigungs-Zugriff**
(`NotificationListenerService`), den man in den Systemeinstellungen selbst
freigibt. Die App führt dorthin. Mitgelesen wird, was die andere App in ihre
Benachrichtigung schreibt – bei Messengern alle Nachrichten einer
Unterhaltung, bei Mail-Apps Betreff und Vorschau.

Nicht mitgelesen werden laufende Meldungen (Musik, Navigation, Downloads),
Anrufe, Wecker, Systemmeldungen und Sammelmeldungen („3 neue Nachrichten").

## Datenschutz

- **Alles bleibt auf dem Gerät.** Gesammelt wird in einer eigenen, kleinen
  Datenbank (`capture.db`) im App-Speicher. Nichts geht an einen Server,
  auch nicht an die KI
- **Nur Apps, die man selbst einschaltet.** Alle anderen Meldungen werden
  im selben Moment verworfen
- **Begrenzt:** höchstens 500 Einträge, Text auf 2000 Zeichen gekürzt,
  doppelte Meldungen zählen einmal
- **Weg ist weg:** Ausschalten löscht das Gesammelte. „Alles löschen" und
  „Konto löschen" räumen auch diese Datenbank leer
- Die App fragt nicht nach `QUERY_ALL_PACKAGES`. Die App-Liste kennt nur
  Apps mit Startsymbol

## Zwei APKs (Play Protect)

Google Play Protect sperrt jede App, die den Benachrichtigungs-Zugriff
anfordert und aus dem Browser, einem Messenger oder dem Dateimanager
installiert wird („App wurde zum Schutz deines Geräts blockiert“). Einen
„Trotzdem installieren“-Knopf gibt es nicht – der Schutz soll Bank-Trojaner
aufhalten, die Einmal-Codes aus Benachrichtigungen mitlesen.

Deshalb baut [release.yml](../.github/workflows/release.yml) zwei APKs:

| Datei | Benachrichtigungs-Zugriff | Installation aus dem Browser |
|:--|:--|:--|
| `Neurohelp-…-android.apk` | nein | geht |
| `Neurohelp-…-android-mit-app-eingang.apk` | ja | Play Protect kurz ausschalten |
| `Neurohelp-…-android-playstore.aab` | ja | – (kommt über Play, da sperrt nichts) |

- **Wie:** `NEUROHELP_APP_INPUT=false` hängt
  `android/app/src/withoutAppInput/AndroidManifest.xml` mit höchster
  Priorität an die Manifeste an. Das nimmt den Dienst per
  `tools:node="remove"` heraus. Ohne den Schalter bleibt er drin
- **In der App:** Der native Teil meldet `available: false`, wenn das
  Manifest den Dienst nicht kennt. Dann bleibt „Aufgaben aus anderen Apps“
  in den Einstellungen unsichtbar
- **Updates:** Beide gibt es zusätzlich je Prozessortyp
  (`….arm64-v8a.apk` usw.), das lädt das App-Update. Der Selbst-Updater lädt immer dieselbe Variante nach, die
  installiert ist ([UPDATES.md](UPDATES.md)). Wechseln geht nur von Hand,
  indem man die andere APK drüber installiert – Einträge bleiben erhalten
- **Geprüft:** [tool/ci/check_app_input.sh](../tool/ci/check_app_input.sh)
  schaut in jede gebaute APK. Rutscht der Zugriff in die Standard-APK, ist
  das CI rot

So kommt die APK mit App-Eingang trotzdem aufs Handy: Play Store →
Profilbild → Play Protect → Zahnrad → „Apps mit Play Protect scannen“ aus,
installieren, wieder einschalten. Die Anleitung steht auch unter jedem
Release und in der README.

## Warum nicht auf iOS

iOS gibt Apps keinen Zugriff auf die Benachrichtigungen anderer Apps. Es gibt
dafür keine Berechtigung, die man erteilen könnte.
