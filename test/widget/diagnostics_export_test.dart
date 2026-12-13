import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/app/startup.dart';
import 'package:neurohelp/core/logging/diagnostics_log.dart';
import 'package:neurohelp/shared/widgets/diagnostics_export.dart';

import '../support/recording_file_saver.dart';

void main() {
  late MemoryDiagnosticsLog log;
  late RecordingFileSaver files;

  setUp(() {
    log = MemoryDiagnosticsLog(folder: '/Android/data/neurohelp/Protokoll');
    files = RecordingFileSaver();
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ListView(children: [child])),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('gibt das Protokoll als Datei weiter und nennt den Ordner', (
    tester,
  ) async {
    log.write('FEHLER', 'native', 'Absturz beim Start');
    await pump(tester, DiagnosticsExport(log: log, files: files));

    expect(find.byKey(const Key('diagnostics_folder')), findsOneWidget);
    expect(find.text('/Android/data/neurohelp/Protokoll'), findsOneWidget);

    await tester.tap(find.byKey(const Key('diagnostics_share')));
    await tester.pumpAndSettle();

    expect(files.saved, hasLength(1));
    expect(files.saved.single.fileName, startsWith('neurohelp-protokoll-'));
    expect(files.saved.single.content, contains('Absturz beim Start'));
  });

  testWidgets('ein leeres Protokoll wird nicht geteilt', (tester) async {
    await pump(tester, DiagnosticsExport(log: log, files: files));

    await tester.tap(find.byKey(const Key('diagnostics_share')));
    await tester.pumpAndSettle();

    expect(files.saved, isEmpty);
    expect(find.text('Das Protokoll ist leer.'), findsOneWidget);
  });

  testWidgets('Leeren leert', (tester) async {
    log.write('INFO', 'start', 'App-Start');
    await pump(tester, DiagnosticsExport(log: log, files: files));

    await tester.tap(find.byKey(const Key('diagnostics_clear')));
    await tester.pumpAndSettle();

    expect(log.lines, isEmpty);
  });

  testWidgets('ohne Protokoll auf der Plattform ist nichts zu sehen', (
    tester,
  ) async {
    await pump(
      tester,
      DiagnosticsExport(log: const NoDiagnosticsLog(), files: files),
    );

    expect(find.byKey(const Key('diagnostics_export')), findsNothing);
  });

  testWidgets('auch der Fehlerbildschirm beim Start bietet das Protokoll an', (
    tester,
  ) async {
    log.write('INFO', 'start', 'Datenbank wird geöffnet');
    await tester.pumpWidget(
      StartupFailureApp(
        error: StateError('kaputt'),
        stackTrace: StackTrace.empty,
        diagnostics: log,
        files: files,
      ),
    );
    await tester.pumpAndSettle();

    final share = find.byKey(const Key('diagnostics_share'));
    await tester.scrollUntilVisible(share, 200);
    await tester.pumpAndSettle();
    // Dort wird gesucht, nicht aufgeräumt.
    expect(find.byKey(const Key('diagnostics_clear')), findsNothing);

    await tester.tap(share);
    await tester.pumpAndSettle();

    expect(files.saved.single.content, contains('Datenbank wird geöffnet'));
  });
}
