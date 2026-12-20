# Updates in der App

Wie eine neue Version vom Merge bis aufs Gerät kommt. Wie das Release selbst
entsteht, steht in [RELEASE.md](RELEASE.md).

| Woher | Wie die App davon erfährt | Wer installiert |
|---|---|---|
| **GitHub (APK)** | prüft selbst, alle 6 Stunden im Hintergrund | die App, auf Wunsch ohne Nachfrage |
| **Google Play** | gar nicht – das macht Play | Play |
| **App Store** | Hinweis aus Apples öffentlicher Suche | der App Store |

---

## Android über GitHub

### Drei Modi

Einstellungen → **Updates**:

- **Automatisch** (Standard) – lädt neue Versionen im WLAN herunter und
  installiert sie, auch wenn die App zu ist. Ab Android 12 ohne Nachfrage,
  davor zeigt Android einmal einen Bestätigungs-Dialog
- **Nur Bescheid sagen** – eine leise Benachrichtigung je neuer Version und
  ein Hinweis im Hauptmenü. Installiert wird erst nach einem Tippen
- **Aus** – keine Prüfung, kein Netz

Kein Modus drängelt: keine roten Punkte, kein Zähler, eine Benachrichtigung
je Version und nicht mehr.

### Ablauf im Hintergrund

1. **WorkManager** prüft alle 6 Stunden, nur mit Netz und nicht bei
   niedrigem Akku. Er überlebt Neustart und geschlossene App
2. Gefragt wird `api.github.com/repos/Phydran6/Neurohelp/releases/latest`.
   Mitgeschickt wird nichts außer der üblichen Anfrage
3. Der **DownloadManager** des Systems lädt das APK – er macht auch dann
   weiter, wenn Android die App beendet. Im automatischen Modus nur über ein
   nicht getaktetes Netz (WLAN), es sei denn, die App ist gerade offen
4. Nach dem Download wird die **SHA-256-Prüfsumme** mit der von GitHub
   veröffentlichten verglichen. Passt sie nicht, wird nichts installiert.
   Zusätzlich muss Android das Update ohnehin mit derselben Signatur sehen
5. Installiert wird über eine **PackageInstaller-Sitzung**. Ab Android 12 mit
   `USER_ACTION_NOT_REQUIRED`: Hat die App sich selbst installiert, läuft das
   Update still durch. Danach meldet eine Benachrichtigung „Neurohelp ist
   aktualisiert"
6. **Nie mitten in der Benutzung.** Android beendet die App, wenn es sie
   ersetzt – von außen sieht das aus wie ein Absturz. Ein stilles Update
   wartet deshalb, solange Neurohelp auf dem Bildschirm ist, und versucht es
   später erneut (nach 10, 20, 30 … Minuten). Hat der User selbst auf
   „Jetzt aktualisieren" getippt, wird sofort eingespielt

### Einmalig nötig

- **„Unbekannte Apps installieren"** für Neurohelp erlauben. Die App fragt
  danach, wenn es so weit ist, und führt direkt in die Systemeinstellung
- **Benachrichtigungen** ab Android 13, sonst bleibt nur der Hinweis in der
  App
- **Wer eine Version vor 0.3.0 hat**, installiert das nächste APK einmal von
  Hand. Ab da kann die App sich selbst aktualisieren

### Zwei APKs, immer dieselbe Variante

Es gibt eine APK ohne und eine mit „Aufgaben aus anderen Apps“
([APP-EINGANG.md](APP-EINGANG.md#zwei-apks-play-protect)). Der Updater
schaut nach, ob die installierte App den Benachrichtigungs-Dienst kennt, und
lädt dann `Neurohelp-X.Y.Z-android.apk` oder
`Neurohelp-X.Y.Z-android-mit-app-eingang.apk`. Fehlt die passende Datei in
einem Release, gibt es für diese Version kein Update – lieber auslassen als
das Feature still dazuholen oder wegnehmen.

Die Release-Notizen enden mit einer Anleitung für die Downloadseite. Sie
steht hinter der Marke `<!-- android-dateien -->`, und die App zeigt beim
Update nur den Teil davor.

### Nur im APK, nicht im Play-Bundle

Die Berechtigungen `REQUEST_INSTALL_PACKAGES` und
`UPDATE_PACKAGES_WITHOUT_USER_ACTION` würde Google Play für eine App wie
diese nicht akzeptieren. Sie stehen deshalb in einem eigenen Manifest
(`android/app/src/selfUpdate/`), das nur beim APK-Build mit
`NEUROHELP_SELF_UPDATE=true` dazukommt. Das AAB für Play enthält sie nicht.

Wurde die App aus Play installiert, schaltet sich der Selbst-Updater ab und
der Abschnitt „Updates" bleibt in den Einstellungen weg – Play aktualisiert
selbst.

---

## iOS

Apple erlaubt keine Installation an sich vorbei. Die App fragt deshalb
`itunes.apple.com/lookup` nach der aktuellen Store-Version und zeigt bei
einer neueren einen ruhigen Hinweis mit Knopf zum App Store. Installieren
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
