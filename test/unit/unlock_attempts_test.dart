import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/security/app_lock.dart';
import 'package:neurohelp/core/security/data/device_app_lock.dart';
import 'package:neurohelp/core/security/unlock_attempts.dart';

/// Die Bremse gegen das Durchprobieren der PIN.
///
/// **Anlass:** Der Zähler lag im Bildschirm. App schließen, App öffnen, und
/// es ging mit fünf frischen Versuchen weiter – bei zehntausend möglichen
/// PINs ist das keine Bremse.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final start = DateTime(2026, 12, 21, 12);

  UnlockAttempts afterFailures(int count) {
    var attempts = UnlockAttempts.none;
    for (var i = 0; i < count; i++) {
      attempts = attempts.afterFailure(start);
    }
    return attempts;
  }

  group('Pause', () {
    test('die ersten vier Fehlversuche kosten nichts', () {
      expect(afterFailures(4).remaining(start), Duration.zero);
    });

    test('sie wächst langsam und hört bei einer Viertelstunde auf', () {
      expect(afterFailures(5).remaining(start), const Duration(seconds: 30));
      expect(afterFailures(10).remaining(start), const Duration(minutes: 1));
      expect(afterFailures(15).remaining(start), const Duration(minutes: 5));
      expect(afterFailures(20).remaining(start), const Duration(minutes: 15));
      expect(afterFailures(500).remaining(start), const Duration(minutes: 15));
    });

    test('sie läuft ab', () {
      final attempts = afterFailures(5);
      expect(
        attempts.remaining(start.add(const Duration(seconds: 20))),
        const Duration(seconds: 10),
      );
      expect(
        attempts.remaining(start.add(const Duration(seconds: 30))),
        Duration.zero,
      );
    });

    test('eine zurückgestellte Uhr hebt sie nicht auf und dehnt sie nicht', () {
      final earlier = start.subtract(const Duration(days: 3));
      final attempts = afterFailures(5);
      expect(attempts.remaining(earlier), const Duration(seconds: 30));

      final clamped = attempts.clampedTo(earlier);
      expect(clamped.failures, 5);
      expect(
        clamped.remaining(earlier.add(const Duration(seconds: 30))),
        Duration.zero,
      );
    });
  });

  test('Unlesbares im Speicher heißt: von vorn, kein Absturz', () {
    expect(UnlockAttempts.fromJson('kaputt').failures, 0);
    expect(UnlockAttempts.fromJson({'failures': 'fünf'}).failures, 0);
    expect(UnlockAttempts.fromJson({'failures': -3}).failures, 0);
  });

  group('DeviceAppLock', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('die Fehlversuche überleben einen Neustart', () async {
      await const DeviceAppLock().saveAttempts(afterFailures(5));

      final again = await const DeviceAppLock().readAttempts();
      expect(again.failures, 5);
      expect(again.remaining(start), const Duration(seconds: 30));
    });

    test('mit der PIN gehen auch die Fehlversuche', () async {
      const lock = DeviceAppLock();
      await lock.setPin('4711');
      await lock.saveAttempts(afterFailures(5));
      await lock.clearPin();

      expect(await lock.hasPin, isFalse);
      expect((await lock.readAttempts()).failures, 0);
    });

    test('prüft die PIN, auch mit mitgetipptem Leerzeichen', () async {
      const lock = DeviceAppLock();
      await lock.setPin('4711 ');

      expect(await lock.unlockWithPin('4711'), UnlockResult.success);
      expect(await lock.unlockWithPin('0000'), UnlockResult.failed);
    });

    test('ein kaputter Eintrag öffnet die App nicht', () async {
      for (final broken in ['kein json', '[]', '{"salt": 1}']) {
        FlutterSecureStorage.setMockInitialValues({'pin_credential': broken});
        expect(
          await const DeviceAppLock().unlockWithPin('4711'),
          UnlockResult.unavailable,
        );
      }
    });

    test('die Fehlermeldung verrät die PIN nicht', () async {
      await expectLater(
        const DeviceAppLock().setPin('987'),
        throwsA(
          isA<ArgumentError>()
              .having((e) => '$e', 'Text', isNot(contains('987')))
              .having((e) => e.message, 'Meldung', contains('mindestens 4')),
        ),
      );
    });
  });
}
