import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/app/app.dart';
import 'package:neurohelp/core/config/app_config.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/security/data/device_app_lock.dart';
import 'package:neurohelp/core/settings/app_settings.dart';
import 'package:neurohelp/features/home/presentation/start_page.dart';
import 'package:neurohelp/features/security/presentation/lock_gate.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Die Sperre nach einer Pause im Hintergrund.
///
/// **Anlass:** Gefragt wurde nur beim Start. Android und iOS halten Apps aber
/// tagelang am Leben – wer ein entsperrtes Handy in die Hand bekam, las
/// einfach weiter.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late AppServices services;
  late DateTime now;

  setUp(() async {
    AppConfig.overrideForTesting(
      const AppConfig(flavor: Flavor.dev, apiBaseUrl: ''),
    );
    now = DateTime(2026, 12, 22, 12);
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    final lock = InMemoryAppLock();
    await lock.setPin('4711');
    services = AppServices.from(database, lock: lock);
    await services.settings.setOnboardingCompleted(completed: true);
  });

  tearDown(() => database.close());

  final lockPin = find.byKey(const Key('lock_pin'));
  final cover = find.byKey(const Key('lock_gate_cover'));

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

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    AppScope(
      services: services,
      child: NeurohelpApp(now: () => now),
    ),
  );

  Future<void> unlock(WidgetTester tester) async {
    await pumpUntil(tester, lockPin);
    await tester.enterText(lockPin, '4711');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lock_submit')));
    await pumpUntil(tester, find.byType(StartPage));
    expect(lockPin, findsNothing);
  }

  void leave(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  Future<void> comeBack(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
  }

  Future<void> beAway(WidgetTester tester, Duration duration) async {
    leave(tester);
    now = now.add(duration);
    await comeBack(tester);
  }

  testWidgets('beim Start steht die Sperre davor, dahinter ist nichts', (
    tester,
  ) async {
    await services.settings.setLockMethod(LockMethod.pin);
    await pumpApp(tester);
    await pumpUntil(tester, lockPin);

    expect(find.byType(StartPage, skipOffstage: false), findsNothing);
    await unlock(tester);
  });

  testWidgets('kurz weg kostet nichts, länger weg fragt neu', (tester) async {
    await services.settings.setLockMethod(LockMethod.pin);
    await pumpApp(tester);
    await unlock(tester);

    await beAway(tester, LockGate.relockAfter - const Duration(seconds: 1));
    expect(lockPin, findsNothing);

    await beAway(tester, LockGate.relockAfter);
    expect(lockPin, findsOneWidget);
    expect(find.byType(StartPage), findsNothing);

    await unlock(tester);
  });

  testWidgets('eine zurückgestellte Uhr umgeht sie nicht', (tester) async {
    await services.settings.setLockMethod(LockMethod.pin);
    await pumpApp(tester);
    await unlock(tester);

    await beAway(tester, const Duration(hours: -2));
    expect(lockPin, findsOneWidget);
  });

  testWidgets('Angefangenes ist danach noch da', (tester) async {
    await services.settings.setLockMethod(LockMethod.pin);
    await pumpApp(tester);
    await unlock(tester);

    final draft = TextEditingController();
    addTearDown(draft.dispose);
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: TextField(key: const Key('draft'), controller: draft),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('draft')), 'halb fertig');

    await beAway(tester, const Duration(hours: 1));
    expect(find.text('halb fertig'), findsNothing);

    // „Zurück" verlässt die App, statt dahinter zu blättern.
    final platformCalls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(platformCalls, contains('SystemNavigator.pop'));
    expect(lockPin, findsOneWidget);

    await tester.enterText(lockPin, '4711');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lock_submit')));
    await pumpUntil(tester, find.byKey(const Key('draft')));
    expect(find.text('halb fertig'), findsOneWidget);
  });

  testWidgets('ohne eingerichtete Sperre fragt nie etwas', (tester) async {
    await pumpApp(tester);
    await pumpUntil(tester, find.byType(StartPage));

    await beAway(tester, const Duration(days: 1));
    expect(lockPin, findsNothing);
    expect(find.byType(StartPage), findsOneWidget);
  });

  testWidgets('wer die Sperre gerade einschaltet, steht nicht davor', (
    tester,
  ) async {
    await pumpApp(tester);
    await pumpUntil(tester, find.byType(StartPage));

    await services.settings.setLockMethod(LockMethod.pin);
    await tester.pumpAndSettle();
    expect(lockPin, findsNothing);

    await beAway(tester, const Duration(hours: 1));
    expect(lockPin, findsOneWidget);
  });

  testWidgets(
    'iOS: im App-Umschalter steht nur der Name',
    (tester) async {
      await services.settings.setLockMethod(LockMethod.pin);
      await pumpApp(tester);
      await unlock(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(cover, findsOneWidget);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(cover, findsNothing);
      expect(lockPin, findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Android: die Übersicht wird nativ verdeckt, solange es eine Sperre gibt',
    (tester) async {
      final calls = <Object?>[];
      const channel = MethodChannel('neurohelp/privacy');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.arguments);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await services.settings.setLockMethod(LockMethod.pin);
      await pumpApp(tester);
      await unlock(tester);
      expect(calls, [true]);

      // Benachrichtigungen herunterziehen lässt nichts verschwinden.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(cover, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      await services.settings.setLockMethod(LockMethod.none);
      await tester.pumpAndSettle();
      expect(calls, [true, false]);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
