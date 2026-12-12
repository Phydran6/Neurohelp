import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/app/startup.dart';

void main() {
  group('guardStartup', () {
    test('ein gelungener Start gibt sein Ergebnis zurück', () async {
      var failed = false;

      final result = await guardStartup(
        () async => 42,
        onFailure: (_, _) => failed = true,
      );

      expect(result, 42);
      expect(failed, isFalse);
    });

    test(
      'eine Ausnahme endet in onFailure statt im stummen Startbild',
      () async {
        Object? seen;

        final result = await guardStartup<int>(
          () async => throw const FormatException('Datenbank kaputt'),
          onFailure: (error, _) => seen = error,
        );

        expect(result, isNull);
        expect(seen, isA<FormatException>());
      },
    );

    test('auch ein Error wird aufgefangen, nicht nur Exceptions', () async {
      Object? seen;

      final result = await guardStartup<int>(
        () async => throw StateError('Plugin nicht bereit'),
        onFailure: (error, _) => seen = error,
      );

      expect(result, isNull);
      expect(seen, isA<StateError>());
    });

    test(
      'ein Start, der nie fertig wird, gilt nach der Frist als gescheitert',
      () async {
        Object? seen;

        final result = await guardStartup<int>(
          () => Completer<int>().future,
          onFailure: (error, _) => seen = error,
          timeout: const Duration(milliseconds: 20),
        );

        expect(result, isNull);
        expect(seen, isA<TimeoutException>());
      },
    );
  });

  group('describeStartupFailure', () {
    test('nennt Version und Fehler', () {
      final text = describeStartupFailure(
        StateError('Plugin nicht bereit'),
        StackTrace.current,
      );

      expect(text, contains('Version: '));
      expect(text, contains('Plugin nicht bereit'));
    });

    test('übersetzt die Zeitüberschreitung in einen lesbaren Satz', () {
      final text = describeStartupFailure(
        TimeoutException('zu lang'),
        StackTrace.empty,
      );

      expect(text, contains('länger als 30 Sekunden'));
    });
  });
}
