import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/settings/app_settings.dart';
import 'package:neurohelp/features/home/presentation/start_page.dart';
import 'package:neurohelp/features/settings/presentation/settings_page.dart';
import 'package:neurohelp/features/update/domain/app_updater.dart';
import 'package:neurohelp/features/update/presentation/app_update_page.dart';
import 'package:neurohelp/features/update/presentation/update_watch.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_app_updater.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late AppServices services;

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
  });
  tearDown(() => database.close());

  Future<void> pump(
    WidgetTester tester,
    AppUpdater updater,
    Widget page,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    services = AppServices.from(database, updater: updater);
    await services.settings.load();
    await tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(home: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder key(String value) => find.byKey(Key(value));
  String text(WidgetTester tester, String id) =>
      tester.widget<Text>(key(id)).data!;

  group('Seite „App-Update"', () {
    testWidgets('zeigt Versionen und Neuigkeiten und installiert auf Knopf', (
      tester,
    ) async {
      final updater = FakeAppUpdater();
      await pump(tester, updater, const AppUpdatePage());

      expect(updater.calls, ['check']);
      expect(find.text('0.8.1 (77)'), findsOneWidget);
      expect(text(tester, 'update_state'), 'Es gibt eine neue Version.');
      expect(key('update_notes'), findsOneWidget);
      expect(
        find.text('Herunterladen und installieren (23 MB)'),
        findsOneWidget,
      );

      await tester.tap(key('update_install'));
      await tester.pumpAndSettle();
      expect(updater.calls, ['check', 'requestNotifications', 'start']);
      expect(text(tester, 'update_progress'), 'Lädt … 5,0 MB von 23 MB');

      await tester.tap(key('update_cancel'));
      await tester.pumpAndSettle();
      expect(key('update_progress'), findsNothing);
      expect(key('update_install'), findsOneWidget);
    });

    testWidgets('aktuell: kein Knopf zum Installieren', (tester) async {
      await pump(tester, FakeAppUpdater(isNewer: false), const AppUpdatePage());
      expect(text(tester, 'update_state'), 'Du hast die neueste Version.');
      expect(key('update_install'), findsNothing);
    });

    testWidgets('ein Fehler beim Prüfen steht da, „Jetzt prüfen" geht wieder', (
      tester,
    ) async {
      final updater = FakeAppUpdater()..checkError = 'GitHub antwortet nicht.';
      await pump(tester, updater, const AppUpdatePage());
      expect(text(tester, 'update_error'), 'GitHub antwortet nicht.');

      updater.checkError = null;
      await tester.tap(key('update_check'));
      await tester.pumpAndSettle();
      expect(key('update_error'), findsNothing);
      expect(key('update_state'), findsOneWidget);
    });

    testWidgets('Rückfrage und Fehler lassen einen neuen Versuch zu', (
      tester,
    ) async {
      final updater = FakeAppUpdater();
      await pump(tester, updater, const AppUpdatePage());
      for (final status in const [
        InstallStatus(InstallState.confirm),
        InstallStatus(InstallState.failed, message: 'Kein Platz.'),
      ]) {
        updater.install.value = status;
        await tester.pumpAndSettle();
        expect(find.textContaining('Erneut versuchen ('), findsOneWidget);
        expect(
          tester.widget<FilledButton>(key('update_install')).onPressed,
          isNotNull,
        );
      }
      expect(text(tester, 'update_progress'), 'Kein Platz.');

      updater.install.value = const InstallStatus(InstallState.installing);
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(key('update_install')).onPressed,
        isNull,
      );
    });

    testWidgets('ohne Freigabe: erst erlauben, dann startet es von selbst', (
      tester,
    ) async {
      final updater = FakeAppUpdater(installAllowed: false);
      await pump(tester, updater, const AppUpdatePage());
      await tester.tap(key('update_install'));
      await tester.pumpAndSettle();
      await tester.tap(key('update_open_install_settings'));
      await tester.pumpAndSettle();
      expect(updater.calls, contains('openInstallSettings'));
      expect(updater.calls, isNot(contains('start')));

      // Hinüber in die Systemeinstellungen und zurück.
      for (final state in const [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      updater.installAllowed = true;
      for (final state in const [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(updater.calls.last, 'start');
    });

    testWidgets('die tägliche Prüfung lässt sich abschalten', (tester) async {
      final updater = FakeAppUpdater(notificationsAllowed: false);
      await pump(tester, updater, const AppUpdatePage());
      expect(key('update_allow_notifications'), findsOneWidget);

      await tester.tap(key('update_auto_check'));
      await tester.pumpAndSettle();
      expect(services.settings.current.updateCheck, isFalse);
      expect(updater.calls.last, 'setAutoCheck false');
      expect(key('update_allow_notifications'), findsNothing);
    });

    testWidgets('aus Google Play: Verweis dorthin, GitHub wird nicht gefragt', (
      tester,
    ) async {
      final updater = FakeAppUpdater(source: UpdateSource.playStore);
      await pump(tester, updater, const AppUpdatePage());
      expect(updater.calls, isEmpty);
      expect(find.text('Im Play Store aktualisieren'), findsOneWidget);
      expect(key('update_install'), findsNothing);
      expect(
        tester.widget<SwitchListTile>(key('update_auto_check')).onChanged,
        isNull,
      );
    });
  });

  group('Startseite', () {
    const home = UpdateWatch(child: StartPage());

    testWidgets('neue Version: Hinweis, Punkt und der Weg zur Seite', (
      tester,
    ) async {
      await pump(tester, FakeAppUpdater(reminder: '0.9.0'), home);
      expect(key('update_hint'), findsOneWidget);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
      // Der Hinweis darf den einen großen Knopf nicht verdecken.
      final hint = find.descendant(
        of: key('update_hint'),
        matching: find.byType(Material),
      );
      expect(
        tester.getRect(hint.first).bottom,
        lessThanOrEqualTo(tester.getRect(key('start_button')).top),
      );

      await tester.tap(find.text('Ansehen'));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdatePage), findsOneWidget);
    });

    testWidgets('heute schon erinnert: nur der Punkt', (tester) async {
      await pump(tester, FakeAppUpdater(), home);
      expect(key('update_hint'), findsNothing);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);
    });

    testWidgets('der Hinweis geht von selbst wieder', (tester) async {
      await pump(tester, FakeAppUpdater(reminder: '0.9.0'), home);
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(key('update_hint'), findsNothing);
    });

    testWidgets('Benachrichtigung angetippt: gleich zur Seite, nur einmal', (
      tester,
    ) async {
      final updater = FakeAppUpdater(openRequested: true);
      await pump(tester, updater, home);
      expect(find.byType(AppUpdatePage), findsOneWidget);

      updater.openRequested = true;
      updater.onOpenRequest!();
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdatePage, skipOffstage: false), findsOneWidget);
    });

    testWidgets('ohne Update-Weg bleibt alles still', (tester) async {
      await pump(tester, const NoAppUpdater(), home);
      expect(key('update_hint'), findsNothing);
      expect(tester.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
    });
  });

  for (final mode in [SettingsMode.guided, SettingsMode.expert]) {
    testWidgets('Einstellungen ($mode) führen zur Seite', (tester) async {
      await AppServices.from(database).settings.setSettingsMode(mode);
      await pump(tester, FakeAppUpdater(), const SettingsPage());
      await tester.ensureVisible(key('settings_app_update'));
      await tester.tap(key('settings_app_update'));
      await tester.pumpAndSettle();
      expect(find.byType(AppUpdatePage), findsOneWidget);
    });
  }

  test('ein altes „aus" gilt weiter, alles andere heißt: prüfen', () async {
    final settings = AppServices.from(database).settings;
    expect((await settings.load()).updateCheck, isTrue);
    for (final (old, expected) in [
      ('off', false),
      ('manual', true),
      ('auto', true),
    ]) {
      await database.raw.insert('settings', {
        'key': 'update_mode',
        'value': old,
        'updated_at': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      expect((await settings.load()).updateCheck, expected, reason: old);
    }
    await settings.setUpdateCheck(enabled: false);
    expect(
      (await AppServices.from(database).settings.load()).updateCheck,
      isFalse,
    );
  });
}
