import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neurohelp/features/update/data/app_store_updater.dart';
import 'package:neurohelp/features/update/domain/update_status.dart';

void main() {
  group('isNewerVersion', () {
    test('vergleicht Zahl für Zahl, nicht als Text', () {
      expect(isNewerVersion('0.10.0', '0.9.3'), isTrue);
      expect(isNewerVersion('0.3.0', '0.2.1'), isTrue);
      expect(isNewerVersion('1.0.0', '0.99.99'), isTrue);
      expect(isNewerVersion('0.2.1', '0.2.1'), isFalse);
      expect(isNewerVersion('0.2.0', '0.2.1'), isFalse);
    });

    test('die fertige Fassung ist neuer als die Vorabversion', () {
      expect(isNewerVersion('0.3.0', '0.3.0-beta.1'), isTrue);
      expect(isNewerVersion('0.3.0-beta.1', '0.3.0'), isFalse);
    });

    test('Unlesbares ist nie ein Update', () {
      expect(isNewerVersion('kaputt', '0.2.1'), isFalse);
      expect(isNewerVersion('v0.3.0', '0.2.1'), isTrue);
    });
  });

  group('UpdateStatus.fromMap', () {
    test('liest, was der native Teil liefert', () {
      final status = UpdateStatus.fromMap({
        'supported': true,
        'mode': 'manual',
        'current': '0.2.1',
        'available': '0.3.0',
        'size': 25000000,
        'state': 'downloading',
        'progress': 0.5,
        'lastCheck': 1700000000000,
        'canInstallPackages': false,
      });
      expect(status.supported, isTrue);
      expect(status.canChooseMode, isTrue);
      expect(status.mode, UpdateMode.manual);
      expect(status.hasUpdate, isTrue);
      expect(status.isBusy, isTrue);
      expect(status.progress, 0.5);
      expect(status.canInstallPackages, isFalse);
    });

    test('Unbekanntes fällt auf sichere Werte zurück', () {
      final status = UpdateStatus.fromMap({'mode': 'quatsch', 'state': 'x'});
      expect(status.supported, isFalse);
      expect(status.mode, UpdateMode.manual);
      expect(status.state, UpdateState.idle);
    });
  });

  group('AppStoreUpdater', () {
    http.Client storeAnswer(Map<String, Object?> body, {int status = 200}) =>
        MockClient((request) async {
          expect(request.url.host, 'itunes.apple.com');
          expect(
            request.url.queryParameters['bundleId'],
            'will.neurohelp.help',
          );
          return http.Response(jsonEncode(body), status);
        });

    test('meldet eine neuere Version im App Store', () async {
      final updater = AppStoreUpdater(
        currentVersion: '0.2.1',
        client: storeAnswer({
          'resultCount': 1,
          'results': [
            {
              'version': '0.3.0',
              'trackViewUrl': 'https://apps.apple.com/de/app/id123',
              'releaseNotes': 'Neu',
            },
          ],
        }),
      );
      final status = await updater.check();
      expect(status.supported, isTrue);
      expect(status.available, '0.3.0');
      expect(status.storeName, 'App Store');
      expect(status.canChooseMode, isFalse);
    });

    test('dieselbe Version ist kein Update', () async {
      final updater = AppStoreUpdater(
        currentVersion: '0.3.0',
        client: storeAnswer({
          'results': [
            {'version': '0.3.0', 'trackViewUrl': 'https://apps.apple.com/x'},
          ],
        }),
      );
      expect((await updater.check()).hasUpdate, isFalse);
    });

    test('noch nicht im Store oder Fehler: still, ohne Ausnahme', () async {
      final empty = AppStoreUpdater(
        currentVersion: '0.2.1',
        client: storeAnswer({'resultCount': 0, 'results': <Object>[]}),
      );
      expect((await empty.check()).supported, isFalse);

      final broken = AppStoreUpdater(
        currentVersion: '0.2.1',
        client: MockClient((_) async => http.Response('kein json', 500)),
      );
      expect((await broken.check()).hasUpdate, isFalse);
    });
  });
}
