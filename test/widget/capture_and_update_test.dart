import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/features/capture/domain/capture.dart';
import 'package:neurohelp/features/home/presentation/main_menu_page.dart';
import 'package:neurohelp/features/tasks/presentation/task_focus_page.dart';
import 'package:neurohelp/features/tasks/presentation/task_start_page.dart';
import 'package:neurohelp/features/update/domain/app_updater.dart';
import 'package:neurohelp/features/update/domain/update_status.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_capture_bridge.dart';

class _FakeUpdater extends NoAppUpdater {
  _FakeUpdater(this.next);

  UpdateStatus next;
  int installs = 0;
  final modes = <UpdateMode>[];

  @override
  Future<UpdateStatus> status() async => next;

  @override
  Future<UpdateStatus> check() async => next;

  @override
  Future<void> configure(UpdateMode mode) async => modes.add(mode);

  @override
  Future<UpdateStart> install() async {
    installs++;
    return UpdateStart.started;
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
  });

  tearDown(() => database.close());

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.pump(const Duration(milliseconds: 32));
    }
    fail('Nicht gefunden: $finder');
  }

  Future<void> pump(WidgetTester tester, AppServices services, Widget page) {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    return tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(home: page),
      ),
    );
  }

  group('Aufgaben aus anderen Apps', () {
    testWidgets('ein Vorschlag wird mit einem Tipp zur Aufgabe', (
      tester,
    ) async {
      final bridge = FakeCaptureBridge([
        CapturedItem(
          id: 'm1',
          packageName: 'com.google.android.gm',
          appLabel: 'Gmail',
          title: 'Krankenkasse',
          text: 'Bitte senden Sie uns die Bescheinigung',
          postedAt: DateTime(2026, 12, 7),
        ),
      ]);
      final services = AppServices.from(database, capture: bridge);
      await services.settings.load();

      await pump(tester, services, const TaskStartPage());
      await pumpUntil(tester, find.byKey(const Key('task_suggestion_m1')));

      // Der Historie-Check sagt „gefunden", nicht „nichts da".
      expect(find.byKey(const Key('history_check_found')), findsOneWidget);
      expect(find.byKey(const Key('task_suggestions_header')), findsOneWidget);

      await tester.tap(
        find.text('Krankenkasse: Bitte senden Sie uns die Bescheinigung'),
      );
      // Eine neue Aufgabe ohne Schritte geht ans Zerlegen.
      await pumpUntil(tester, find.byKey(const Key('task_step_field')));
      expect(bridge.stored, isEmpty);
    });

    CapturedItem mail() => CapturedItem(
      id: 'm1',
      packageName: 'com.google.android.gm',
      appLabel: 'Gmail',
      title: 'Krankenkasse',
      text: 'Bescheinigung fehlt',
      postedAt: DateTime(2026, 12, 7),
    );

    testWidgets('vom Zerlegen bis zum Ende führt ein Knopf in die App', (
      tester,
    ) async {
      final bridge = FakeCaptureBridge([mail()])
        ..installed['com.google.android.gm'] = 'Gmail';
      final services = AppServices.from(database, capture: bridge);
      await services.settings.load();
      final button = find.byKey(const Key('open_source_app'));

      await pump(tester, services, const TaskStartPage());
      await pumpUntil(tester, find.byKey(const Key('task_suggestion_m1')));
      await tester.tap(find.byKey(const Key('task_suggestion_m1')));

      await pumpUntil(tester, button);
      expect(find.byKey(const Key('task_step_field')), findsOneWidget);
      expect(find.text('Gmail öffnen'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('task_step_field')),
        'Bescheinigung suchen',
      );
      await tester.pump();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(bridge.opened.single.app.packageName, 'com.google.android.gm');
      // Der Sprung zur Nachricht braucht die Id der Benachrichtigung.
      expect(bridge.opened.single.notificationId, 'm1');

      await tester.tap(find.byKey(const Key('task_start')));
      await pumpUntil(tester, find.byKey(const Key('focus_step')));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(bridge.opened, hasLength(2));

      await tester.tap(find.byKey(const Key('focus_complete')));
      await pumpUntil(tester, find.byKey(const Key('focus_done')));
      // Mit Knopf schließt sich der Abschluss nicht von selbst.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(bridge.opened, hasLength(3));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('klappt das Öffnen nicht, sagt die App Bescheid', (
      tester,
    ) async {
      final bridge = FakeCaptureBridge([mail()])
        ..installed['com.google.android.gm'] = 'Gmail'
        ..openWorks = false;
      final services = AppServices.from(database, capture: bridge);
      await services.settings.load();
      final entryId = await services.captureInbox.accept(mail());
      await services.tasks.addSteps(entryId, titles: ['Suchen']);

      await pump(
        tester,
        services,
        TaskFocusPage(entryId: entryId, title: 'Krankenkasse'),
      );
      await pumpUntil(tester, find.byKey(const Key('open_source_app')));
      await tester.tap(find.byKey(const Key('open_source_app')));
      await pumpUntil(
        tester,
        find.text('Gmail lässt sich gerade nicht öffnen.'),
      );
    });

    testWidgets('kein Knopf ohne Herkunft oder ohne installierte App', (
      tester,
    ) async {
      final services = AppServices.from(
        database,
        capture: FakeCaptureBridge([]),
      );
      await services.settings.load();
      final own = await services.tasks.createTask('Wäsche');
      final foreign = await services.captureInbox.accept(mail());

      for (final entryId in [own, foreign]) {
        await services.tasks.addSteps(entryId, titles: ['Anfangen']);
        await pump(
          tester,
          services,
          TaskFocusPage(key: ValueKey(entryId), entryId: entryId, title: 'x'),
        );
        await pumpUntil(tester, find.byKey(const Key('focus_step')));
        expect(find.byKey(const Key('open_source_app')), findsNothing);
      }
    });

    testWidgets('ohne Lesen bleibt alles wie gehabt', (tester) async {
      final services = AppServices.from(database);
      await services.settings.load();
      await pump(tester, services, const TaskStartPage());
      await pumpUntil(tester, find.byKey(const Key('history_check_empty')));
      expect(find.byKey(const Key('task_suggestions_header')), findsNothing);
    });
  });

  group('Update-Hinweis im Menü', () {
    testWidgets('„Nur Bescheid sagen": ruhiger Hinweis mit Knopf', (
      tester,
    ) async {
      final updater = _FakeUpdater(
        const UpdateStatus(
          supported: true,
          canChooseMode: true,
          mode: UpdateMode.manual,
          current: '0.2.1',
          available: '0.3.0',
        ),
      );
      final services = AppServices.from(database, updater: updater);
      await services.settings.load();

      await pump(tester, services, const MainMenuPage());
      await pumpUntil(tester, find.byKey(const Key('update_banner')));
      expect(find.textContaining('0.3.0'), findsOneWidget);

      await tester.tap(find.byKey(const Key('update_banner_install')));
      await tester.pumpAndSettle();
      expect(updater.installs, 1);
    });

    testWidgets('„Automatisch": kein Hinweis, das läuft von allein', (
      tester,
    ) async {
      final services = AppServices.from(
        database,
        updater: _FakeUpdater(
          const UpdateStatus(
            supported: true,
            canChooseMode: true,
            current: '0.2.1',
            available: '0.3.0',
          ),
        ),
      );
      await services.settings.load();
      await pump(tester, services, const MainMenuPage());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update_banner')), findsNothing);
    });

    testWidgets('ohne Update-Weg (Play, Tests) bleibt alles still', (
      tester,
    ) async {
      final services = AppServices.from(database);
      await services.settings.load();
      await pump(tester, services, const MainMenuPage());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update_banner')), findsNothing);
    });
  });

  test('der Update-Modus übersteht einen Neustart', () async {
    final services = AppServices.from(database);
    expect((await services.settings.load()).updateMode, UpdateMode.auto);
    await services.settings.setUpdateMode(UpdateMode.manual);
    final again = AppServices.from(database);
    expect((await again.settings.load()).updateMode, UpdateMode.manual);
  });
}
