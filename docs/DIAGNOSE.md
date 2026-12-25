# Fehlerprotokoll (Android)

Anlass: Die App startete auf einem Gerät nicht mehr. Es gab keine Meldung, und
ohne PC und `adb` auch kein Log. `developer.log` aus Dart kommt im Release-Build
nirgends an. Seitdem schreibt die App selbst mit.

## Was drinsteht

- **Jeder Start:** App-Version, Build, Android-Version, Gerätemodell
- **Startschritte:** Activity erstellt, Flutter-Engine bereit, Datenbank,
  Backend, KI-Zugänge, Einstellungen, erstes Bild. Hängt der Start, zeigt die
  letzte Zeile, wo
- **Fehler:** alles, was über `AppLogger` ab Stufe *info* läuft (in
  Debug-Builds auch *debug*), unbehandelte Flutter- und Dart-Fehler, Fehler
  beim Selbst-Update
- **Abstürze im nativen Teil** (Java/Kotlin) mit Stacktrace, direkt im Moment
  des Absturzes
- **Warum die App zuletzt geendet hat** (ab Android 11, beim nächsten Start
  nachgetragen): Absturz, Absturz im Flutter-Kern, eingefroren (ANR, mit
  Thread-Stacks), wenig Speicher, vom User beendet …

**Keine Inhalte.** `AppLogger` bekommt nach der Projektregel nur technische
Meldungen. Fehlertexte schreiben aber andere: sqflite hängt bei einem Fehler
die gespeicherten Werte an, eine Adresse kann ein Token tragen. Deshalb läuft
jeder Text aus Dart erst durch `lib/core/logging/log_redaction.dart`. Das nimmt
Datenbank-Werte, zitierte Textstellen, Token, Schlüssel, Telefonnummern in
`tel:`-Adressen und Mail-Adressen heraus. Danach sind Fehlertexte auf 2000
Zeichen gekürzt, Stacks auf 20 Zeilen. Fehler aus dem nativen Teil laufen nicht
durch diesen Filter.

## Wo es liegt

```
Android/data/will.neurohelp.help/files/Protokoll/
  neurohelp-protokoll.txt      aktuell
  neurohelp-protokoll.1.txt    die vorige Datei
```

Ab 256 KB wird die aktuelle Datei zur vorigen, und eine neue beginnt. Mehr als
etwa 512 KB werden es also nie. Ist kein externer Speicher eingehängt, liegt
der Ordner im privaten Speicher der App (`files/Protokoll/`).

Der Ordner gehört nicht zur Android-Sicherung (`data_extraction_rules.xml`
nimmt nur `Sicherungen/` mit).

## Rankommen

| Weg | Für wen |
|:--|:--|
| **Hilfe → Fehlerprotokoll → Protokoll teilen** | alle. Öffnet das Teilen-Blatt mit einer `.txt`-Datei |
| **Fehlermeldung beim Start → Protokoll teilen** | wenn die App bis Flutter kommt, aber der Start scheitert |
| **USB am PC:** `Interner Speicher/Android/data/will.neurohelp.help/files/Protokoll/` | wenn die App gar nicht mehr aufgeht |
| `adb pull /sdcard/Android/data/will.neurohelp.help/files/Protokoll/` | mit Entwickleroptionen |

Ab Android 11 zeigen viele Dateimanager auf dem Telefon selbst den Ordner
`Android/data` nicht mehr an. Über USB am PC und über `adb` geht es weiterhin.

## Technik

- `android/.../NeurohelpApplication.kt`: das Früheste, was läuft. Richtet das
  Protokoll und den Absturzfänger ein (`Thread.setDefaultUncaughtExceptionHandler`,
  danach weiter an den vorigen Handler, damit Android den Absturz wie gewohnt
  behandelt)
- `android/.../diagnostics/DiagnosticLog.kt`: Datei, Rotation, frühere
  Beendigungen (`ActivityManager.getHistoricalProcessExitReasons`)
- Kanal `neurohelp/diagnostics`: `log`, `read`, `location`, `clear`
- `lib/core/logging/diagnostics_log.dart`: die Dart-Seite. `AppLogger.attach`
  hängt sie als Erstes in `main()` ein
- iOS: kein eigenes Protokoll. Abstürze landen dort in den Absturzberichten
  von Apple (TestFlight, Xcode Organizer)
