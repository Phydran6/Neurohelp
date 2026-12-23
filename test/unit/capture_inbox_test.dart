import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/history/domain/history_entry.dart';
import 'package:neurohelp/core/history/domain/history_event.dart';
import 'package:neurohelp/features/capture/domain/capture.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/fake_capture_bridge.dart';

CapturedItem item(
  String id, {
  CaptureMode mode = CaptureMode.suggest,
  String? title = 'Mama',
  String? text = 'Kannst du morgen beim Arzt anrufen?',
  int minute = 0,
}) => CapturedItem(
  id: id,
  packageName: 'com.whatsapp',
  appLabel: 'WhatsApp',
  title: title,
  text: text,
  mode: mode,
  postedAt: DateTime(2026, 12, 7, 10, minute),
);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late AppServices services;
  late FakeCaptureBridge bridge;

  Future<void> start(List<CapturedItem> items) async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    bridge = FakeCaptureBridge(items);
    services = AppServices.from(database, capture: bridge);
  }

  tearDown(() => database.close());

  test('„gleich als Aufgabe" legt eine Aufgabe an und räumt ab', () async {
    await start([item('a', mode: CaptureMode.task)]);

    final suggestions = await services.captureInbox.sync();

    expect(suggestions, isEmpty);
    expect(bridge.removed, ['a']);
    final tasks = await services.history.openEntries(
      feature: HistoryFeature.task,
    );
    expect(tasks.single.title, 'Mama: Kannst du morgen beim Arzt anrufen?');

    // Der volle Text steht im Protokoll.
    final events = await services.history.eventsFor(tasks.single.id);
    final note = events.firstWhere((e) => e.kind == HistoryEventKind.noteAdded);
    expect(note.note, contains('Aus WhatsApp'));
    expect(note.note, contains('beim Arzt anrufen'));
  });

  test('Vorschläge bleiben liegen, bis jemand entscheidet', () async {
    await start([item('a'), item('b', minute: 5)]);

    final suggestions = await services.captureInbox.sync();

    // Neueste zuerst.
    expect(suggestions.map((s) => s.id), ['b', 'a']);
    expect(bridge.removed, isEmpty);
    expect(
      await services.history.openEntries(feature: HistoryFeature.task),
      isEmpty,
    );

    await services.captureInbox.dismiss(suggestions.first);
    final entryId = await services.captureInbox.accept(suggestions.last);

    expect(bridge.stored, isEmpty);
    expect((await services.history.entryById(entryId))!.isOpen, isTrue);
  });

  test('inzwischen abgeschaltete Apps werden verworfen', () async {
    await start([item('a', mode: CaptureMode.off)]);
    expect(await services.captureInbox.sync(), isEmpty);
    expect(bridge.removed, ['a']);
  });

  test('Aufgaben aus älteren Versionen kennen nur die App', () async {
    await start(const []);
    bridge.installed['com.whatsapp'] = 'WhatsApp';
    final entryId = await services.tasks.createTask('Alt');
    await services.history.logEvent(
      entryId,
      HistoryEventKind.noteAdded,
      data: {'source': 'com.whatsapp'},
    );

    final source = await services.captureInbox.sourceOf(entryId);
    expect(source!.app.label, 'WhatsApp');
    expect(source.notificationId, isNull);
  });

  test('„Konto löschen" räumt auch den Eingang leer', () async {
    await start(const []);
    await services.wipeLocalData();
    expect(bridge.wiped, isTrue);
  });

  group('taskTitle', () {
    test('kürzt lange Nachrichten', () {
      final long = item('x', title: null, text: 'Wort ' * 40).taskTitle();
      expect(long.length, lessThanOrEqualTo(80));
      expect(long, endsWith('…'));
    });

    test('ohne Text: woher es kam', () {
      expect(item('x', title: ' ', text: null).taskTitle(), 'Aus WhatsApp');
    });

    test('Zeilenumbrüche werden Leerzeichen', () {
      expect(
        item('x', title: 'Chef', text: 'Bitte\n\nBericht').taskTitle(),
        'Chef: Bitte Bericht',
      );
    });
  });
}
