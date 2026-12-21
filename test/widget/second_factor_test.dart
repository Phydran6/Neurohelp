import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/app/app.dart';
import 'package:neurohelp/core/account/account_repository.dart';
import 'package:neurohelp/core/account/data/unconfigured_account_repository.dart';
import 'package:neurohelp/core/config/app_config.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/settings/app_settings.dart';
import 'package:neurohelp/features/settings/presentation/settings_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Account extends LocalAccountRepository {
  _Account() : super(enforcesSecondFactor: true);

  String? changedTo;

  @override
  Future<Account> changePassword(String newPassword) async {
    final account = await super.changePassword(newPassword);
    changedTo = newPassword;
    return account;
  }
}

/// Der zweite Faktor bei heiklen Aktionen (Konzept, Abschnitt 13).
///
/// **Anlass:** Supabase lehnt sie nach einer neuen Anmeldung ab, solange kein
/// Code nachgereicht wurde. Die App hatte dafür keinen Ort – wer Zwei-Faktor
/// eingerichtet hatte, kam weder an sein Passwort noch wieder heraus.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late AppServices services;
  late _Account account;

  setUp(() async {
    AppConfig.overrideForTesting(
      const AppConfig(flavor: Flavor.dev, apiBaseUrl: ''),
    );
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    account = _Account();
    services = AppServices.from(database, account: account);
    await account.signUp(
      username: 'tester',
      email: 'tester@example.com',
      password: 'altesPasswort',
    );
    await account.confirmMfaEnrollment(
      factorId: 'f',
      code: LocalAccountRepository.testCode,
    );
  });

  tearDown(() => database.close());

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 60; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.pump(const Duration(milliseconds: 32));
    }
    fail('Nicht gefunden: $finder');
  }

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1200, 3600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> pumpSettings(WidgetTester tester) async {
    await services.settings.setSettingsMode(SettingsMode.expert);
    bigScreen(tester);
    await tester.pumpWidget(
      AppScope(
        services: services,
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('settings_change_password')));
  }

  Future<void> startPasswordChange(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('settings_change_password')));
    await pumpUntil(tester, find.byKey(const Key('settings_password_field')));
    for (final key in ['settings_password_field', 'settings_password_repeat']) {
      await tester.enterText(find.byKey(Key(key)), 'neuesPasswort');
    }
    await tester.tap(find.byKey(const Key('settings_password_save')));
    await pumpUntil(tester, find.byKey(const Key('second_factor_dialog')));
  }

  Future<void> enterCode(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(const Key('second_factor_code')), code);
    await tester.tap(find.byKey(const Key('second_factor_submit')));
    await tester.pumpAndSettle();
  }

  testWidgets('Passwort ändern fragt nach dem Code und macht dann weiter', (
    tester,
  ) async {
    await pumpSettings(tester);
    await startPasswordChange(tester);
    expect(account.changedTo, isNull);

    await enterCode(tester, '000000');
    expect(find.byKey(const Key('second_factor_problem')), findsOneWidget);
    expect(account.changedTo, isNull);

    await enterCode(tester, LocalAccountRepository.testCode);
    expect(find.byKey(const Key('second_factor_dialog')), findsNothing);
    expect(account.changedTo, 'neuesPasswort');
  });

  testWidgets('Abbrechen lässt alles beim Alten und sagt es', (tester) async {
    await pumpSettings(tester);
    await startPasswordChange(tester);

    await tester.tap(find.byKey(const Key('second_factor_cancel')));
    await pumpUntil(tester, find.byKey(const Key('settings_message')));

    expect(account.changedTo, isNull);
    expect(find.textContaining('geblieben, wie es war'), findsOneWidget);
  });

  testWidgets('Zwei-Faktor entfernen geht nur mit Code', (tester) async {
    await pumpSettings(tester);
    await tester.tap(find.byKey(const Key('settings_mfa')));
    await pumpUntil(tester, find.byKey(const Key('second_factor_dialog')));
    expect(await account.hasMfa(), isTrue);

    await enterCode(tester, LocalAccountRepository.testCode);
    expect(await account.hasMfa(), isFalse);
  });

  testWidgets('Konto löschen: ohne Code bleibt auch das Gerät unangetastet', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.tap(find.byKey(const Key('settings_delete_account')));
    await pumpUntil(tester, find.byKey(const Key('settings_delete_confirm')));
    await tester.tap(find.byKey(const Key('settings_delete_confirm')));
    await pumpUntil(tester, find.byKey(const Key('second_factor_dialog')));
    await tester.tap(find.byKey(const Key('second_factor_cancel')));
    await tester.pumpAndSettle();

    expect(await account.currentAccount(), isNotNull);
    expect(services.settings.current.settingsMode, SettingsMode.expert);
  });

  testWidgets('Zurücksetzen setzt das Passwort, obwohl die Seite wechselt', (
    tester,
  ) async {
    // Der Code aus der Mail meldet an, und die App tauscht die
    // Anmeldeseite aus – mitten im Zurücksetzen.
    await account.signOut();
    await services.settings.setOnboardingCompleted(completed: true);
    bigScreen(tester);
    await tester.pumpWidget(
      AppScope(services: services, child: const NeurohelpApp()),
    );
    await pumpUntil(tester, find.byKey(const Key('onb_email')));

    await tester.tap(find.byKey(const Key('onb_forgot')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('onb_email')),
      'tester@example.com',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('onb_send_reset')));
    await pumpUntil(tester, find.byKey(const Key('onb_new_password')));
    await tester.enterText(
      find.byKey(const Key('onb_code')),
      LocalAccountRepository.testCode,
    );
    await tester.enterText(
      find.byKey(const Key('onb_new_password')),
      'neuesPasswort',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('onb_reset')));
    await pumpUntil(tester, find.byKey(const Key('second_factor_dialog')));

    await enterCode(tester, LocalAccountRepository.testCode);
    expect(account.changedTo, 'neuesPasswort');
  });
}
