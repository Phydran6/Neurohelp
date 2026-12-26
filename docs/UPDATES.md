# Updates in der App

Wie eine neue Version vom Merge bis aufs Gerät kommt. Wie das Release selbst
entsteht, steht in [RELEASE.md](RELEASE.md).

| Woher | Wie die App davon erfährt | Wer installiert |
|---|---|---|
| **GitHub (APK)** | prüft einmal am Tag, auch bei geschlossener App | die App, auf Knopfdruck |
| **Google Play** | gar nicht – das macht Play | Play |
| **App Store** | prüft einmal am Tag beim Öffnen | der App Store |

Vorbild ist das App-Update der RIMPERIO-App, auf ausdrücklichen Wunsch des
Projektinhabers: gleiche Seite, gleiche tägliche Erinnerung, gleicher Ablauf.

---

## Die Seite „App-Update“

Einstellungen → **App-Update**
([app_update_page.dart](../lib/features/update/presentation/app_update_page.dart)):

- installierte und neueste Version, letzte Prüfung, Erscheinungsdatum
- **Jetzt prüfen** (Symbol oben). Beim Öffnen wird ohnehin nachgesehen
- **Herunterladen und installieren** mit Größe, Fortschritt, *Download
  abbrechen* und *Erneut versuchen*
- **Täglich automatisch prüfen** an/aus
- woher die App installiert ist, und was in der neuen Version steckt

Aus dem Play Store oder App Store installiert, führt der Knopf dorthin.

### Wie sie sich meldet

- ein **Punkt** am Zahnrad der Startseite und an „App-Update“ in den
  Einstellungen, solange es etwas Neues gibt
- **einmal am Tag** eine Benachrichtigung, bis das Update installiert ist. Im
  Hintergrund nur von 8 bis 21 Uhr. Eine neuere Version meldet sich sofort.
  Tippen öffnet die Seite
- beim Öffnen der App zur selben Gelegenheit ein kurzer Hinweis mit
  *Ansehen*, aber nur auf der Startseite, nie mitten in einem Ablauf

Der Schalter stellt Prüfung und Erinnerung ganz ab. Der Punkt hat die Farbe
der App, nicht Rot.

---

## Android über GitHub

Die Arbeit macht nativer Code unter
`android/app/src/main/kotlin/will/neurohelp/help/update/`, weil sie ohne
Flutter weiterlaufen muss:

| Datei | Aufgabe |
|---|---|
| `UpdateRules.kt` | Entscheidungen ohne Android: Release lesen, passende Datei, wann erinnern (`UpdateRulesTest`) |
| `UpdateCheck.kt` | GitHub fragen, tägliche Prüfung, Stand für die App |
| `UpdateInstaller.kt` | Download, Prüfsumme, Installation, hängengebliebene Versuche |
| `UpdateNotifications.kt` | alle Benachrichtigungen |

### Prüfen

**WorkManager** weckt die App alle drei Stunden, nur mit Netz und nicht bei
niedrigem Akku. GitHub wird dabei höchstens einmal in 24 Stunden gefragt
(`api.github.com/repos/Phydran6/Neurohelp/releases/latest`); die übrigen
Male sorgen nur dafür, dass die Erinnerung in die Zeit zwischen 8 und 21 Uhr
fällt. Ohne Erlaubnis für Benachrichtigungen passiert im Hintergrund nichts.

### Installieren

1. Der **DownloadManager** des Systems lädt die Datei. Er macht auch dann
   weiter, wenn die App geschlossen wird, und setzt nach einem Netzwechsel
   selbst wieder auf
2. Beim Übergeben an Android wird die **SHA-256-Prüfsumme** gerechnet und
   mit der von GitHub verglichen. Passt sie nicht, wird nichts installiert.
   Zusätzlich verlangt Android dieselbe Signatur wie bei der installierten App
3. Installiert wird über eine **PackageInstaller-Sitzung**. Ab Android 12
   ohne Rückfrage, sobald Neurohelp sich einmal selbst aktualisiert hat.
   Sonst fragt Android nach: bei offener App sofort, sonst über die
   Benachrichtigung „… ist bereit“
4. Android beendet die App beim Ersetzen. Danach meldet eine
   Benachrichtigung die neue Version; Tippen öffnet die App

Bleibt etwas hängen (Rückfrage weggewischt, App unterwegs beendet), erkennt
die Seite das und bietet *Erneut versuchen* an. Ein neuer Versuch verwirft
den alten.

### Einmalig nötig

- **„Unbekannte Apps installieren“** für Neurohelp erlauben. Die App fragt
  danach, wenn es so weit ist, führt in die Systemeinstellung und macht nach
  der Rückkehr von selbst weiter
- **Benachrichtigungen** ab Android 13. Gefragt wird beim ersten Update.
  Fehlt die Erlaubnis, steht auf der Seite ein Knopf dafür
- **Wer eine Version vor 0.3.0 hat**, installiert das nächste APK einmal von
  Hand

### Welche Datei geladen wird

Es gibt eine APK ohne und eine mit „Aufgaben aus anderen Apps“
([APP-EINGANG.md](APP-EINGANG.md#zwei-apks-play-protect)), und beide je
Prozessortyp – etwa ein Drittel so groß wie die für alle Geräte:

```
Neurohelp-X.Y.Z-android.apk                       für alle Geräte
Neurohelp-X.Y.Z-android.arm64-v8a.apk             fast alle aktuellen Handys
Neurohelp-X.Y.Z-android.armeabi-v7a.apk
Neurohelp-X.Y.Z-android.x86_64.apk
Neurohelp-X.Y.Z-android-mit-app-eingang[.…].apk   dieselben vier mit App-Eingang
```

Der Updater nimmt immer die Variante, die installiert ist, und darin die
Datei für den Prozessor, sonst die für alle Geräte. Fehlt die Variante in
einem Release, gibt es für diese Version kein Update – lieber auslassen als
das Feature still dazuholen oder wegnehmen.

Alle APKs eines Releases haben denselben **Versionscode**. Flutter vergibt
bei `--split-per-abi` eigentlich verschiedene; `build.gradle.kts` gleicht das
aus und `tool/ci/check_version_code.sh` prüft es vor jedem Release.

Die Release-Notizen enden mit einer Anleitung für die Downloadseite. Sie
steht hinter der Marke `<!-- android-dateien -->`, und die App zeigt nur den
Teil davor.

### Nur im APK, nicht im Play-Bundle

Die Berechtigungen `REQUEST_INSTALL_PACKAGES` und
`UPDATE_PACKAGES_WITHOUT_USER_ACTION` würde Google Play für eine App wie
diese nicht akzeptieren. Sie stehen deshalb in einem eigenen Manifest
(`android/app/src/selfUpdate/`), das nur beim APK-Build mit
`NEUROHELP_SELF_UPDATE=true` dazukommt. Das AAB für Play enthält sie nicht.

Wurde die App aus Play installiert, schaltet sich der Selbst-Updater ab. Die
Seite zeigt dann nur die Version und einen Knopf zu Play.

---

## iOS

Apple erlaubt keine Installation an sich vorbei. Die App fragt deshalb
`itunes.apple.com/lookup` nach der aktuellen Store-Version. Seite, Punkt und
der tägliche Hinweis beim Öffnen sind wie auf Android, der Knopf führt in den
App Store. Benachrichtigungen bei geschlossener App gibt es nicht. Installieren
tut das iPhone selbst – mit eingeschalteten automatischen App-Updates auch
im Hintergrund.

Dass neue Versionen ohne Klick im Store landen, regelt die Pipeline
(`deploy.yml`, Lane `release_store`), nicht die App.

### Zurückgestellt: Live Activity beim Anruf

Auf Android liegt beim Telefonieren eine schwebende Karte über dem
Anrufbildschirm. Das iOS-Gegenstück wäre eine Live Activity. Sie braucht eine
eigene Widget-Extension in Xcode und neue Provisioning-Profile – beides lässt
sich ohne Mac nicht bauen und nicht prüfen. Bis dahin bleibt auf iOS der
Begleitbildschirm in der App.
