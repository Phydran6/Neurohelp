import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neurohelp/features/update/data/android_github_updater.dart';
import 'package:neurohelp/features/update/data/app_store_updater.dart';
import 'package:neurohelp/features/update/domain/app_updater.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  test('readableNotes macht aus dem Changelog lesbaren Text', () {
    expect(
      readableNotes(
        '### Added\n\n'
        '- **Fehlerprotokoll** (Android). Schreibt mit,\n'
        '  was unter `Android/data` passiert\n'
        '- Zweiter Punkt, siehe [Doku](https://example.com)\n\n'
        '### Fixed\n\nEin Absatz',
      ),
      'Neu\n\n'
      '• Fehlerprotokoll (Android). Schreibt mit, was unter Android/data '
      'passiert\n\n'
      '• Zweiter Punkt, siehe Doku\n\n'
      'Behoben\n\nEin Absatz',
    );
  });

  group('AndroidGithubUpdater', () {
    const channel = MethodChannel('neurohelp/update');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    final info = <String, Object?>{
      'version': '0.8.1',
      'fromPlay': false,
      'selfInstall': true,
      'installAllowed': false,
      'notificationsAllowed': false,
      'lastCheck': 1700000000000,
      'newer': true,
      'latest': {
        'version': '0.9.0',
        'notes': '### Added\n\n- Neues',
        'page': 'https://github.com/x',
        'published': '2026-12-26T10:00:00Z',
        'size': 23000000,
      },
    };

    late Map<String, Object? Function()> answers;
    late List<MethodCall> calls;

    setUp(() {
      answers = {};
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return answers[call.method]?.call();
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    /// So meldet sich der native Teil von sich aus.
    Future<void> fromNative(String method, [Object? arguments]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, arguments)),
          (_) {},
        );

    test('liest den Stand und meldet die neue Version', () async {
      answers['check'] = () => info;
      final updater = AndroidGithubUpdater();
      final result = await updater.check();

      expect(result.source, UpdateSource.github);
      expect(result.isNewer, isTrue);
      expect(result.canSelfInstall, isTrue);
      expect(result.installAllowed, isFalse);
      expect(result.notificationsAllowed, isFalse);
      expect(result.latest!.sizeBytes, 23000000);
      expect(result.latest!.notes, 'Neu\n\n• Neues');
      expect(updater.available.value!.version, '0.9.0');
    });

    test('Unbekanntes fällt auf sichere Werte zurück', () {
      final result = parseUpdateInfo({'newer': true, 'lastCheck': 'x'});
      expect(result.isNewer, isFalse);
      expect(result.canSelfInstall, isFalse);
      expect(result.latest, isNull);
      expect(InstallStatus.fromMap({'state': 'x'}).state, InstallState.idle);
    });

    test('eine gescheiterte Prüfung sagt, warum', () async {
      answers['check'] = () => throw PlatformException(
        code: 'native',
        message: 'GitHub ist gerade nicht erreichbar.',
      );
      await expectLater(
        AndroidGithubUpdater().check(),
        throwsA(
          isA<UpdateException>().having(
            (e) => e.message,
            'message',
            'GitHub ist gerade nicht erreichbar.',
          ),
        ),
      );
    });

    test('die tägliche Prüfung setzt auch den Punkt', () async {
      answers['autoCheck'] = () => null; // heute schon erinnert
      answers['info'] = () => info;
      final updater = AndroidGithubUpdater();
      expect(await updater.autoCheck(), isNull);
      expect(updater.available.value, isNotNull);
    });

    test(
      'Start: Fortschritt kommt an, ein zweiter Start stört nicht',
      () async {
        answers['progress'] = () => {
          'state': 'downloading',
          'received': 50,
          'total': 200,
        };
        final updater = AndroidGithubUpdater();
        await updater.start();
        expect(updater.install.value.progress, 0.25);
        await updater.start();
        expect(calls.where((c) => c.method == 'start'), hasLength(1));

        // Bis hierher wird regelmäßig nachgefragt, danach nicht mehr.
        await fromNative('install', {'state': 'failed', 'message': 'Kaputt'});
        expect(updater.install.value.state, InstallState.failed);
        expect(updater.install.value.message, 'Kaputt');
      },
    );

    test('ein Start, der nicht geht, wird zum Stand', () async {
      answers['start'] = () =>
          throw PlatformException(code: 'start', message: 'Kein Platz.');
      final updater = AndroidGithubUpdater();
      await updater.start();
      expect(updater.install.value.state, InstallState.failed);
      expect(updater.install.value.message, 'Kein Platz.');
    });

    test('die Rückfrage von Android sperrt keinen neuen Versuch', () {
      const status = InstallStatus(InstallState.confirm);
      expect(status.isBusy, isFalse);
      expect(status.isActive, isTrue);
    });

    test('eine angetippte Benachrichtigung kommt an', () async {
      var opened = 0;
      AndroidGithubUpdater().onOpenRequest = () => opened++;
      await fromNative('open');
      expect(opened, 1);
    });
  });

  group('AppStoreUpdater', () {
    late Directory folder;
    setUp(() => folder = Directory.systemTemp.createTempSync('update_test'));
    tearDown(() => folder.deleteSync(recursive: true));

    var requests = 0;
    setUp(() => requests = 0);

    AppStoreUpdater updater(
      Object? body, {
      int status = 200,
      String current = '0.2.1',
      DateTime Function()? now,
    }) => AppStoreUpdater(
      currentVersion: current,
      now: now ?? DateTime.now,
      memory: () async => File('${folder.path}/update.txt'),
      client: MockClient((request) async {
        requests++;
        expect(request.url.host, 'itunes.apple.com');
        expect(request.url.queryParameters['bundleId'], 'will.neurohelp.help');
        return http.Response.bytes(utf8.encode(jsonEncode(body)), status);
      }),
    );

    const answer = {
      'results': [
        {
          'version': '0.3.0',
          'trackViewUrl': 'https://apps.apple.com/de/app/id123',
          'releaseNotes': 'Schöner',
        },
      ],
    };

    test('meldet eine neuere Version im App Store', () async {
      final info = await updater(answer).check();
      expect(info.source, UpdateSource.appStore);
      expect(info.isNewer, isTrue);
      expect(info.latest!.version, '0.3.0');
      expect(info.latest!.notes, 'Schöner');
      expect(info.canSelfInstall, isFalse);
    });

    test('dieselbe Version ist kein Update', () async {
      final info = await updater(answer, current: '0.3.0').check();
      expect(info.isNewer, isFalse);
    });

    test('noch nicht im Store oder Fehler: sagt es, stürzt nicht ab', () async {
      final empty = updater({'resultCount': 0, 'results': <Object>[]});
      await expectLater(empty.check(), throwsA(isA<UpdateException>()));
      final broken = updater('kaputt', status: 500);
      await expectLater(broken.check(), throwsA(isA<UpdateException>()));
      expect(await broken.autoCheck(), isNull);
    });

    test('erinnert einmal am Tag, auch über einen Neustart hinweg', () async {
      var now = DateTime(2026, 12, 26, 9);
      final first = updater(answer, now: () => now);
      expect(await first.autoCheck(), '0.3.0');
      now = DateTime(2026, 12, 26, 20);
      expect(await first.autoCheck(), isNull);
      expect(requests, 1);
      expect(await updater(answer, now: () => now).autoCheck(), isNull);

      now = DateTime(2026, 12, 27, 9);
      expect(await first.autoCheck(), '0.3.0');
    });

    test('ausgeschaltet fragt sie nicht', () async {
      final off = updater(answer);
      await off.setAutoCheck(enabled: false);
      expect(await off.autoCheck(), isNull);
      expect(requests, 0);
    });
  });
}
