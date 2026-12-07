import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/features/calls/domain/call_companion.dart';
import 'package:neurohelp/features/calls/domain/call_launcher.dart';
import 'package:neurohelp/features/calls/domain/call_plan.dart';
import 'package:neurohelp/features/calls/presentation/call_active_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Merkt sich, was das Fenster über der Telefon-App getan hätte.
class _FakeCompanion implements CallCompanion {
  final shown = <CallPlan>[];
  int hidden = 0;
  String noteInWindow = '';

  @override
  List<CompanionStyle> get availableStyles => const [
    CompanionStyle.overlay,
    CompanionStyle.splitScreen,
  ];

  @override
  bool get supportsLiveNotes => true;

  @override
  Future<bool> get isPermissionGranted async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<void> show(CallPlan plan, {required CompanionStyle style}) async =>
      shown.add(plan);

  @override
  Future<void> update(CallPlan plan) async {}

  @override
  Future<void> hide() async => hidden++;

  @override
  Future<String> takeNote() async {
    hidden++;
    return noteInWindow;
  }
}

class _Dialer implements CallLauncher {
  @override
  Future<bool> dial(String number) async => true;
}

/// Die Anrufbegleitung auf Android (Konzept, Abschnitt 8a).
///
/// Bisher gab es dafür nur die Schnittstelle – während des Anrufs erschien
/// nie etwas. Geprüft wird hier der Teil in Dart: wann das Fenster kommt,
/// wann es geht und dass die Notiz daraus nicht verloren geht.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late AppServices services;
  late _FakeCompanion companion;
  late String planId;

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    companion = _FakeCompanion();
    services = AppServices.from(
      database,
      dialer: _Dialer(),
      companion: companion,
    );
    await services.settings.load();
    final plan = await services.calls.create(category: 'Arzt');
    await services.calls.save(
      plan.copyWith(
        goal: 'Termin für einen Sehtest',
        contactNumber: '030 1234567',
        talkingPoints: ['Nachmittags passt besser'],
      ),
    );
    planId = plan.id;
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

  Future<void> lifecycle(
    WidgetTester tester,
    List<AppLifecycleState> states,
  ) async {
    for (final state in states) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> dialWithOverlay(WidgetTester tester) async {
    await tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(home: CallActivePage(planId: planId)),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('call_dial')));
    await tester.tap(find.byKey(const Key('call_dial')));

    // Beim ersten Anruf einmal die Frage, wie begleitet werden soll.
    await pumpUntil(tester, find.byKey(const Key('companion_overlay')));
    await tester.tap(find.byKey(const Key('companion_overlay')));
    await pumpUntil(tester, find.byKey(const Key('call_outcome_question')));
  }

  testWidgets('das Fenster erscheint beim Wechsel zur Telefon-App', (
    tester,
  ) async {
    await dialWithOverlay(tester);
    expect(services.settings.current.companionStyle, CompanionStyle.overlay);

    await lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);

    expect(companion.shown, hasLength(1));
    expect(companion.shown.single.talkingPoints, ['Nachmittags passt besser']);
    expect(companion.shown.single.goal, 'Termin für einen Sehtest');
  });

  testWidgets('zurück in der App ist die Notiz aus dem Fenster da', (
    tester,
  ) async {
    await dialWithOverlay(tester);
    await lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);

    companion.noteInWindow = 'Termin am Dienstag, 15 Uhr';
    await lifecycle(tester, [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);

    final field = tester.widget<TextField>(find.byKey(const Key('call_note')));
    expect(field.controller!.text, 'Termin am Dienstag, 15 Uhr');
    expect(companion.hidden, 1);

    await tester.tap(find.byKey(const Key('call_yes')));
    await tester.pumpAndSettle();
    final plan = await services.calls.byId(planId);
    expect(plan!.note, 'Termin am Dienstag, 15 Uhr');
  });

  testWidgets('ohne Fenster-Wahl erscheint auch keins', (tester) async {
    await services.settings.setCompanionStyle(CompanionStyle.splitScreen);
    await tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(home: CallActivePage(planId: planId)),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('call_dial')));
    await tester.tap(find.byKey(const Key('call_dial')));
    // Die Frage kommt nicht noch einmal.
    await pumpUntil(tester, find.byKey(const Key('call_outcome_question')));
    expect(find.byKey(const Key('companion_overlay')), findsNothing);

    await lifecycle(tester, [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]);
    expect(companion.shown, isEmpty);
  });
}
