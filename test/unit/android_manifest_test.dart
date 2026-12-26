import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/backup/backup_vault.dart';

/// Prüft das Android-Manifest.
///
/// Anlass: Der erste Alpha-Build konnte kein Konto anlegen. Flutter legt die
/// Internet-Berechtigung nur in den Debug- und Profile-Manifesten an – im
/// Release fehlte sie, die App hatte schlicht keinen Netzzugriff. Der Fehler
/// fällt in keinem Test und in keinem Emulator-Debuglauf auf.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml');

  group('AndroidManifest', () {
    test('erlaubt Netzzugriff auch im Release', () {
      final content = manifest.readAsStringSync();

      expect(
        content,
        contains('android.permission.INTERNET'),
        reason:
            'Ohne diese Berechtigung schlagen Konto, Reset-Mail und KI-Proxy '
            'im Release-Build fehl – im Debug-Build aber nicht.',
      );
    });

    test('kennt den Rückweg aus einer Bestätigungs-Mail', () {
      final content = manifest.readAsStringSync();

      // Die App arbeitet mit Codes aus der Mail, weil Links aus Mail-Apps
      // im falschen Browser landen. Der Link steht trotzdem in jeder Mail –
      // ohne dieses Schema passiert beim Antippen gar nichts.
      expect(
        content,
        contains('android:scheme="will.neurohelp.help"'),
        reason:
            'Muss zur Site-URL des Supabase-Projekts passen, '
            'siehe docs/BACKEND.md.',
      );
      expect(content, contains('android.intent.category.BROWSABLE'));
    });

    test('baut die Activity bei keiner Einstellungsänderung neu auf', () {
      final content = manifest.readAsStringSync();
      final match = RegExp(
        r'android:configChanges="([^"]+)"',
      ).firstMatch(content);
      expect(match, isNotNull);
      final handled = match!.group(1)!.split('|').toSet();

      // Fehlt eine davon, startet Android die Activity neu, und Flutter
      // startet die ganze App ein zweites Mal – mitten im Start hing sie
      // danach bis zum Fehlerbildschirm. Fett gedruckte Schrift ist eine
      // Bedienungshilfe; wer sie umschaltet, verlor bisher alles, was gerade
      // offen war.
      expect(
        handled,
        containsAll(<String>[
          'orientation',
          'keyboardHidden',
          'keyboard',
          'screenSize',
          'smallestScreenSize',
          'locale',
          'layoutDirection',
          'fontScale',
          'screenLayout',
          'density',
          'uiMode',
          'touchscreen',
          'navigation',
          'mcc',
          'mnc',
          'colorMode',
          'fontWeightAdjustment',
          'grammaticalGender',
        ]),
      );
    });

    test('das Selbst-Update steckt nicht im Haupt-Manifest', () {
      final content = manifest.readAsStringSync();

      // Google Play lehnt Apps ab, die sich an Play vorbei installieren.
      // Die Berechtigung gehört deshalb nur in die APK für GitHub
      // (src/selfUpdate, eingebunden über NEUROHELP_SELF_UPDATE).
      expect(
        content,
        isNot(contains('android.permission.REQUEST_INSTALL_PACKAGES')),
      );
      expect(content, isNot(contains('android.permission.QUERY_ALL_PACKAGES')));

      final selfUpdate = File(
        'android/app/src/selfUpdate/AndroidManifest.xml',
      ).readAsStringSync();
      expect(selfUpdate, contains('REQUEST_INSTALL_PACKAGES'));
      expect(selfUpdate, contains('UPDATE_PACKAGES_WITHOUT_USER_ACTION'));
    });

    test('richtet das Fehlerprotokoll vor allem anderen ein', () {
      final content = manifest.readAsStringSync();

      // Die eigene Application-Klasse ist das Früheste, was läuft. Nur dort
      // fängt das Protokoll auch Abstürze, bevor Flutter steht
      // (docs/DIAGNOSE.md).
      expect(content, contains('android:name=".NeurohelpApplication"'));
    });

    test('der Benachrichtigungs-Leser ist nur für das System bindbar', () {
      final content = manifest.readAsStringSync();
      expect(
        content,
        contains(
          'android:permission="android.permission.'
          'BIND_NOTIFICATION_LISTENER_SERVICE"',
        ),
      );
    });

    test('die Standard-APK kann den Benachrichtigungs-Leser abwerfen', () {
      // Play Protect sperrt jede App mit Benachrichtigungs-Zugriff, die aus
      // dem Browser installiert wird – ohne „Trotzdem installieren“. Die
      // Standard-APK für GitHub nimmt den Dienst deshalb über dieses
      // Zusatz-Manifest heraus (NEUROHELP_APP_INPUT=false). Stimmt der Name
      // nicht mit dem im Haupt-Manifest überein, entfernt es nichts.
      final content = manifest.readAsStringSync();
      expect(
        content,
        contains('android:name=".capture.CaptureListenerService"'),
      );

      final without = File(
        'android/app/src/withoutAppInput/AndroidManifest.xml',
      ).readAsStringSync();
      expect(
        without,
        contains(
          'android:name="will.neurohelp.help.capture.CaptureListenerService"',
        ),
      );
      expect(without, contains('tools:node="remove"'));

      final gradle = File('android/app/build.gradle.kts').readAsStringSync();
      expect(gradle, contains('src/withoutAppInput/AndroidManifest.xml'));
    });

    test('Release und Updater nennen die zwei APKs gleich', () {
      // Der Updater lädt immer die Variante, die installiert ist. Heißt die
      // Datei im Release anders, findet er keine – oder die falsche.
      final release = File('.github/workflows/release.yml').readAsStringSync();
      final updater = File(
        'android/app/src/main/kotlin/will/neurohelp/help/update/UpdateRules.kt',
      ).readAsStringSync();

      expect(updater, contains('APP_INPUT_SUFFIX = "mit-app-eingang"'));
      expect(release, contains(r'Neurohelp-${v}-android-mit-app-eingang.apk'));
      expect(release, contains(r'Neurohelp-${v}-android.apk'));
      // Und die kleineren je Prozessortyp, in beiden Varianten.
      expect(release, contains(r'Neurohelp-${v}-android.${abi}.apk'));
      expect(
        release,
        contains(r'Neurohelp-${v}-android-mit-app-eingang.${abi}.apk'),
      );
      expect(release, contains('NEUROHELP_APP_INPUT: "false"'));

      // Die Anleitung unter den Release-Notizen bleibt aus der App draußen.
      final notes = File('scripts/release_notes_android.md').readAsStringSync();
      expect(updater, contains('NOTES_END = "<!-- android-dateien -->"'));
      expect(notes, startsWith('<!-- android-dateien -->'));
    });

    test('fragt keine Berechtigungen, die die App nicht braucht', () {
      final content = manifest.readAsStringSync();

      // Die App liest keine Kontakte und keinen Standort. Wer das ergänzt,
      // soll darüber stolpern.
      expect(content, isNot(contains('READ_CONTACTS')));
      expect(content, isNot(contains('ACCESS_FINE_LOCATION')));
      expect(content, isNot(contains('READ_EXTERNAL_STORAGE')));
    });

    test('nimmt die Sicherung in die Gerätesicherung mit', () {
      final content = manifest.readAsStringSync();

      // Ohne diese drei Zeilen überlebt keine Sicherung eine
      // Neuinstallation – und der Einstieg beim ersten Start findet dann
      // nie etwas. Das fällt in keinem Emulator-Lauf auf.
      expect(content, contains('android:allowBackup="true"'));
      expect(
        content,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        content,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
        reason: 'Ab Android 12 gelten die alten Regeln nicht mehr.',
      );
    });
  });

  group('Sicherungsregeln', () {
    final rules = File('android/app/src/main/res/xml/backup_rules.xml');
    final extraction = File(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    );

    test('nehmen nur die Sicherungsdatei mit, nichts sonst', () {
      // Erlaubnisliste statt Sperrliste: Ohne diese Dateien würde Android
      // die gesamte App nach Google sichern, inklusive der Datenbank. Das
      // wäre eine Cloud-Speicherung, um die niemand gebeten hat
      // (Konzept, Abschnitt 14).
      for (final file in [rules, extraction]) {
        // Ohne die Kommentare: Dort steht die Begründung, warum Datenbank
        // und Einstellungen draußen bleiben – und genau diese Wörter würde
        // die Prüfung sonst finden.
        final content = file.readAsStringSync().replaceAll(
          RegExp(r'<!--.*?-->', dotAll: true),
          '',
        );

        expect(
          content,
          contains(
            '<include domain="root" '
            'path="app_flutter/${DeviceBackupVault.folderName}/" />',
          ),
          reason:
              'path_provider legt den Dokumentenordner auf Android nach '
              'app_flutter/, nicht nach files/.',
        );
        expect(
          content,
          isNot(contains('domain="file"')),
          reason: 'files/ ist der falsche Ort – dort liegt keine Sicherung.',
        );
        expect(
          content,
          isNot(contains('database')),
          reason:
              'Die Datenbank steckt bereits in der Sicherungsdatei, und '
              'zwar in einer Form, die eine andere Schemaversion übersteht.',
        );
        expect(
          content,
          isNot(contains('sharedpref')),
          reason: 'Dort liegen PIN und Wiederherstellungs-Codes.',
        );
      }
    });

    test('decken Cloud-Sicherung und Gerätewechsel getrennt ab', () {
      final content = extraction.readAsStringSync();

      // Android 12 trennt beides, und was nicht dasteht, wird nicht
      // mitgenommen.
      expect(content, contains('<cloud-backup>'));
      expect(content, contains('<device-transfer>'));
    });
  });
}
