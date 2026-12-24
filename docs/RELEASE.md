# Release & Deployment

Ziel: **Merge nach `main`, alles andere läuft von selbst.** Kein Tag von Hand,
keine Versionsnummer von Hand, kein Klick in App Store Connect.

```
Merge nach main → CI grün → auto-release.yml → release.yml → deploy.yml
                             Version, Changelog,   AAB/APK/IPA,   Play internal,
                             Tag                   GitHub-Release App Store
```

Abschalten lässt sich der Automatismus mit der Repository-Variable
`AUTO_RELEASE=false`. Von Hand auslösen: *Actions → Auto-Release → Run
workflow*, dort lässt sich die Stufe (patch/minor/major) auch erzwingen.

---

## Branches

Einer bleibt, alles andere ist Arbeitsmaterial:

| Branch | Zweck |
|---|---|
| `main` | Produktiv. Nur von hier wird getaggt und veröffentlicht |
| Arbeitszweige | Ein Zweig je Vorhaben, danach weg |

Der Weg ist immer derselbe: einen Zweig für das Vorhaben aufmachen, per Pull
Request nach `main`, dann taggen und den Zweig löschen. Jeder Zweig durchläuft
dieselbe CI.

Ein dauerhafter `develop` stand hier früher als Zwischenstation. Er wurde nie
so benutzt – gearbeitet wurde von Anfang an in Zweigen je Vorhaben, und
`develop` lief dabei still hinter `main` her. Beschrieben steht jetzt, was
tatsächlich passiert.

---

## Was beim Merge passiert

`auto-release.yml` startet, sobald die CI auf `main` grün ist, und prüft, dass
`main` noch auf dem getesteten Stand steht. Dann:

1. **Version bestimmen** – `dart run tool/release.dart plan` liest die
   Commits seit dem letzten Tag (Conventional Commits, siehe
   [Versionierung](#versionierung)). Ohne releasewürdigen Commit endet der
   Lauf still
2. **Dateien nachziehen** – `dart run tool/release.dart apply <version>`:
   `pubspec.yaml`, `AppVersion.fallbackName`, `[Unreleased]` in
   `CHANGELOG.md` wird zum Versionsabschnitt (leer? Dann aus den
   Commit-Texten), Download-Links und Abzeichen im README, Store-Texte für
   App Store (4000 Zeichen) und Play (500 Zeichen)
3. **Commit `chore(release): vX.Y.Z [skip ci]` und Tag** – beides in einem
   atomaren Push
4. **`release.yml` anstoßen** – ein Tag, den ein Workflow pusht, startet
   selbst keinen Workflow. Deshalb ruft auto-release ihn direkt auf
5. **`deploy.yml` anstoßen** – das macht `release.yml` selbst, sobald das
   GitHub-Release steht. Auf den iOS-Build wartet es dabei nicht

### Wenn kein Mac-Rechner frei ist

Xcode 27 gibt es bei GitHub nur auf wenigen Rechnern. Findet sich nach rund
einer Viertelstunde keiner, bricht GitHub den Job ab. Damit das Android nicht
aufhält, läuft iOS überall nebenher:

- **CI auf `main`** baut kein iOS. Das ist im Pull Request schon geprüft, und
  dort bleibt es Pflicht vor dem Merge
- **`release.yml`** veröffentlicht mit den Android-Dateien. Das IPA kommt nach,
  sobald es fertig ist. Fehlt der Rechner, bleibt der Lauf rot und das Release
  ohne IPA – der App Store ist davon nicht betroffen
- **`deploy.yml`** startet den iOS-Upload bis zu zwölfmal neu
  (`scripts/retry_ios_deploy.sh`), aber nur, wenn wirklich kein Rechner frei
  war, und nur, solange es keine neuere Version gibt

Der Preis: Ein iOS-Fehler, der erst durch den Merge entsteht, fällt beim
Upload auf, wenn Android schon draußen ist.

Wer den Changelog-Eintrag lieber selbst formuliert, schreibt ihn wie bisher
unter `[Unreleased]` – er wird dann unverändert übernommen.

---

## Versionsnummern

Format `<major>.<minor>.<patch>`, die Build-Nummer hängt die CI an. Regeln
siehe [Versionierung](#versionierung).

**Ab 0.2.0 ohne `-alpha.N`.** Bis 0.1.0-alpha.13 trug jede Version diesen
Zusatz. Apple nimmt ihn nicht an, deshalb hieß auf TestFlight jede Alpha nur
„0.1.0“, unterscheidbar nur an der Build-Nummer. Ohne Zusatz steht auf iOS und
Android dieselbe Version.

Die Build-Nummer ist keine Version. Android nimmt die Lauf-Nummer von Deploy,
iOS die größere von Lauf-Nummer und höchster Nummer bei Apple. Beide können
deshalb voneinander abweichen.

---

## Ablauf

| Schritt | Wo | Was passiert |
|---|---|---|
| 1 | `release.yml` | Version aus dem Tag lesen, Release-Notes aus CHANGELOG.md schneiden |
| 2 | `release.yml` | Android: signiertes AAB + APK bauen |
| 3 | `release.yml` | iOS: signiertes IPA bauen (fastlane match) |
| 4 | `release.yml` | GitHub-Release mit Android-Dateien und Notizen anlegen, IPA folgt |
| 5 | `deploy.yml` | AAB + „Was ist neu" → Play-Track aus `PLAY_TRACK` (Standard `internal`) |
| 6 | `deploy.yml` | IPA → App Store, zur Prüfung eingereicht und nach Freigabe automatisch veröffentlicht |

### iOS: direkt in den App Store

Standard ist die Lane `release_store`: Build hochladen, Release-Notes
setzen, zur Prüfung einreichen. Eine noch wartende ältere Einreichung wird
zurückgezogen (`reject_if_possible`). Nach Apples Freigabe geht die Version
ohne weiteren Klick live.

| Repository-Variable | Standard | Wirkung |
|---|---|---|
| `IOS_DEPLOY_TARGET` | `store` | `testflight` lädt nur nach TestFlight hoch |
| `IOS_AUTOMATIC_RELEASE` | `true` | `false`: nach der Freigabe wartet Apple auf einen Klick |
| `AUTO_RELEASE` | an | `false` schaltet den Merge-Automatismus ab |

Für die Einreichung braucht Apple Kontaktdaten und ein Demo-Konto: die
Secrets `REVIEW_EMAIL`, `REVIEW_DEMO_USER`, `REVIEW_DEMO_PASSWORD`. Fehlen
sie, fällt der Lauf mit einer Warnung auf TestFlight zurück.

Die Build-Nummer ist immer `github.run_number` – dadurch steigt sie monoton, wie es beide
Stores verlangen.

Fehlen Store-Secrets, überspringen die betroffenen Schritte sich selbst mit einer Warnung.
Die Pipeline bleibt grün, es entstehen unsignierte Artefakte.

---

## Vor dem ersten Release: einmalige Einrichtung

### 1. Android-Signatur

Upload-Keystore erzeugen:

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

`android/app/build.gradle.kts` um die Release-Signatur ergänzen (nach `flutter create`
einmalig einzupflegen):

```kotlin
import java.util.Properties
import java.io.FileInputStream

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    signingConfigs {
        create("release") {
            if (keystorePropertiesFile.exists()) {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
        }
    }
}
```

`key.properties` und die `.jks` sind in [.gitignore](../.gitignore) – sie werden in der CI aus
Secrets erzeugt.

### 2. Google Play

1. Play Developer Account anlegen (25 $ einmalig)
2. App mit Package `will.neurohelp.help` anlegen, eine Version manuell hochladen (Play verlangt
   das für den ersten Upload)
3. Google-Cloud-Service-Account mit Play-Console-Zugriff anlegen, JSON-Schlüssel herunterladen

### 3. Apple

1. Apple Developer Program (99 $/Jahr)
2. App-ID `will.neurohelp.help` in App Store Connect anlegen
3. App-Store-Connect-API-Key (`.p8`) erzeugen
4. `fastlane match` einrichten – privates Repo für die Zertifikate:
   ```bash
   cd ios && fastlane match init
   ```

---

## GitHub-Secrets

Repository → Settings → Secrets and variables → Actions.

### Android

| Secret | Inhalt |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `base64 -w0 upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | Store-Passwort |
| `ANDROID_KEY_ALIAS` | z.B. `upload` |
| `ANDROID_KEY_PASSWORD` | Key-Passwort |
| `PLAY_SERVICE_ACCOUNT_JSON` | kompletter Inhalt des Service-Account-JSON |

### iOS

| Secret | Inhalt |
|---|---|
| `APPSTORE_API_KEY_ID` | Key-ID des App-Store-Connect-Keys |
| `APPSTORE_API_ISSUER_ID` | Issuer-ID |
| `APPSTORE_API_PRIVATE_KEY` | Inhalt der `.p8`, base64-kodiert |
| `MATCH_GIT_URL` | URL des privaten match-Zertifikats-Repos |
| `MATCH_PASSWORD` | Passphrase für match |
| `APPLE_ID` | Apple-ID des Entwicklerkontos |
| `DEVELOPER_TEAM_ID` | Team-ID |
| `APPSTORE_TEAM_ID` | App-Store-Connect-Team-ID |

Base64 unter Windows:

```bash
[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Clipboard
```

---

## Versionierung

[Semantic Versioning](https://semver.org/lang/de/): `MAJOR.MINOR.PATCH`

- `MAJOR` – Brüche im Datenmodell oder in Nutzerabläufen
- `MINOR` – neues Feature, abwärtskompatibel
- `PATCH` – Fehlerbehebungen

Die Stufe ergibt sich aus den Commits seit dem letzten Tag:

| Commit | Stufe |
|---|---|
| `feat:` | minor |
| `fix:`, `perf:`, `refactor:`, `chore(deps):` | patch |
| `!` oder `BREAKING CHANGE:` | major – vor 1.0 nur minor |
| `docs:`, `test:`, `ci:`, `chore:`, Scope `ci`/`docs`/`test`/`release` | kein Release |

Nur Versionen mit Bindestrich (`1.2.0-beta.1`) werden als Vorabversion
markiert. Alle anderen sind „latest", damit die App-interne Update-Prüfung
und der Link `releases/latest/download/Neurohelp-android.apk` sie finden.

- `1.0.0`, sobald die App den Alpha-Hinweis ablegt – dafür einmal
  *Run workflow* mit `major` oder die Version von Hand in `pubspec.yaml`
  setzen (eine ungetaggte, höhere Version dort gewinnt)

Wie die App selbst Updates findet: [UPDATES.md](UPDATES.md).

### Release-Schritte von Hand (nur wenn `AUTO_RELEASE=false`)

1. `CHANGELOG.md`: `[Unreleased]` in `[X.Y.Z] - JJJJ-MM-TT` umbenennen, neuen leeren
   `[Unreleased]`-Block darüber anlegen, Vergleichs-Links unten anpassen
2. `pubspec.yaml`: `version:` auf `X.Y.Z+1` setzen, dieselbe Version in
   `AppVersion.fallbackName` ([app_version.dart](../lib/core/config/app_version.dart))
3. Download-Links in `README.md` auf die neue Version setzen
4. Committen, dann taggen:
   ```bash
   git tag vX.Y.Z && git push origin main --tags
   ```

---

## Store-Promotion

Achtung API-Namen: `alpha` = geschlossener Test, `beta` = **offener** Test.
Den offenen Test gibt es für neue private Konten erst nach dem Produktionszugriff.

Wohin jedes Release automatisch geht, bestimmt die Repository-Variable
`PLAY_TRACK` (Settings → Secrets and variables → Actions → Variables):

| `PLAY_TRACK` | Play Console | Wer bekommt es |
|---|---|---|
| `internal` (Standard) | Interner Test | bis zu 100 eingetragene Tester |
| `alpha` | Geschlossener Test | Tester auf der Liste / Opt-in-Link |
| `beta` | Offener Test | **alle**: im Play Store als „Early Access" |

### Automatisch in „Early Access"

Mit `PLAY_TRACK=beta` landet jeder Merge nach `main`, der ein Release
auslöst, ohne Klick im offenen Test. Einmalig vorher, in der Play Console:

1. **Produktionszugriff** muss da sein (privates Konto: erst nach dem
   geschlossenen Test, siehe [RELEASE-CHECKLISTE.md](RELEASE-CHECKLISTE.md)).
   Vorher gibt es den offenen Test nicht, und der Upload scheitert.
2. **Testen → Offener Test**: Länder auswählen und einmal eine Version
   veröffentlichen (oder `promote.yml` mit `step: open` – stuft die aktuelle
   Version aus dem geschlossenen Test hoch).
3. **Veröffentlichungsübersicht → Verwaltete Veröffentlichung aus.** Sonst
   wartet jede geprüfte Version auf einen Klick auf „Veröffentlichen".
4. Repository-Variable `PLAY_TRACK=beta` setzen.

Google prüft jede Version, das dauert Stunden bis wenige Tage. Danach geht
sie von selbst raus. Die Release-Notizen („Was ist neu") schreibt
`deploy.yml` aus dem Changelog, gekürzt auf Googles 500 Zeichen.

### Von Hand hochstufen

`Actions → In den Store hochstufen → target: android`:

| `step` | Fastlane-Lane | Weg |
|---|---|---|
| `closed` | `promote_closed` | internal → alpha |
| `open` | `promote_open` | alpha → beta |
| `production` | `promote_production` | `PLAY_TRACK` (alpha oder beta) → production, mit Rollout-Anteil |
| `metadata` | `metadata_only` | nur Store-Texte und Bilder |

---

## Alpha ohne Store

Für die Alpha-Phase (Konzept, Abschnitt 19, Punkt 12) reicht das APK aus dem GitHub-Release.
Direkt verteilbar, kein Play-Konto nötig. iOS braucht dagegen **immer** die
Developer-Mitgliedschaft – auch für Sideloading.
