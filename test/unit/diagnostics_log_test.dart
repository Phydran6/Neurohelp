import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/logging/app_logger.dart';
import 'package:neurohelp/core/logging/diagnostics_log.dart';
import 'package:neurohelp/shared/widgets/diagnostics_export.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('AppLogger schreibt ins Fehlerprotokoll', () {
    late MemoryDiagnosticsLog log;

    setUp(() {
      log = MemoryDiagnosticsLog();
      AppLogger.attach(log);
    });

    // Der Zulieferer ist statisch – ohne das schriebe jeder folgende Test
    // in dieses Protokoll.
    tearDown(() => AppLogger.attach(const NoDiagnosticsLog()));

    test('Meldung, Bereich und Stufe kommen an', () {
      AppLogger.info('Datenbank wird geöffnet', scope: 'start');

      expect(log.lines, ['INFO [start] Datenbank wird geöffnet']);
    });

    test('ein Fehler kommt samt Art und Stack an', () {
      AppLogger.error(
        'Start gescheitert',
        scope: 'startup',
        error: StateError('kaputt'),
        stackTrace: StackTrace.current,
      );

      expect(log.lines.single, startsWith('ERROR [startup] Start gescheitert'));
      expect(log.lines.single, contains('StateError: Bad state: kaputt'));
      expect(log.lines.single, contains('diagnostics_log_test.dart'));
    });
  });

  group('formatEntry', () {
    test('kürzt lange Fehlertexte und lange Stacks', () {
      final stack = StackTrace.fromString(
        List.generate(50, (i) => '#$i frame $i').join('\n'),
      );

      final text = AppLogger.formatEntry(
        'Meldung',
        error: 'x' * 5000,
        stackTrace: stack,
      );

      expect(text.length, lessThan(3500));
      expect(text, contains('#19 frame 19'));
      expect(text, isNot(contains('#20 frame 20')));
      expect(text, contains('30 weitere Zeilen'));
    });
  });

  test('der Dateiname sortiert sich nach Datum', () {
    expect(
      diagnosticsFileName(DateTime(2026, 3, 4, 5, 6)),
      'neurohelp-protokoll-2026-03-04-0506.txt',
    );
  });

  test('„Gerät leerräumen" leert auch das Protokoll', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    final database = await AppDatabase.open(path: inMemoryDatabasePath);
    addTearDown(database.close);

    final log = MemoryDiagnosticsLog()..write('INFO', 'start', 'App-Start');
    final services = AppServices.from(database, diagnostics: log);

    await services.wipeLocalData();

    expect(log.lines, isEmpty);
  });
}
