import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/ai/custom/custom_endpoint.dart';
import 'package:neurohelp/core/ai/custom/custom_endpoint_account.dart';
import 'package:neurohelp/core/ai/custom/custom_endpoint_store.dart';
import 'package:neurohelp/core/ai/data/custom_endpoint_ai_client.dart';
import 'package:neurohelp/core/ai/data/layered_ai_client.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/features/ai_handoff/domain/claude_app.dart';
import 'package:neurohelp/features/ai_handoff/presentation/ai_handoff.dart';
import 'package:neurohelp/features/settings/presentation/ai_endpoint_page.dart';
import 'package:neurohelp/features/tasks/presentation/task_steps_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeClaudeApp implements ClaudeApp {
  String? shared;
  int opened = 0;
  bool works = true;

  @override
  Future<bool> share(String text, {Rect? origin}) async {
    shared = text;
    return works;
  }

  @override
  Future<bool> open() async {
    opened++;
    return works;
  }
}

/// Die Übergabe an die Claude-App: Frage hinüber, Antwort zurück.
void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
  });

  late AppDatabase database;
  late _FakeClaudeApp claude;
  String? clipboard;

  setUp(() async {
    database = await AppDatabase.open(path: inMemoryDatabasePath);
    claude = _FakeClaudeApp();
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') {
            return clipboard == null ? null : {'text': clipboard};
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    await database.close();
  });

  Future<void> pumpUntil(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 40; attempt++) {
      if (finder.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(finder, findsWidgets);
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Bis zur Übergabeseite, aus einem echten Ablauf heraus.
  Future<void> askInTask(WidgetTester tester) async {
    final account = CustomEndpointAccount(
      store: InMemoryCustomEndpointStore(CustomAiEndpoint.claudeApp),
    );
    await account.load();
    final handoff = AiHandoff(app: claude);
    final services = AppServices.from(
      database,
      customAi: account,
      aiHandoff: handoff,
      ai: LayeredAiClient(
        const [],
        own: [
          CustomEndpointAiClient(
            account: account,
            enabled: false,
            handoff: handoff.ask,
          ),
        ],
      ),
    );
    await services.settings.setAiEnabled(enabled: true);

    await tester.pumpWidget(
      AppScope(
        services: services,
        child: MaterialApp(
          navigatorKey: handoff.navigatorKey,
          home: const TaskStepsPage(),
        ),
      ),
    );
    await pumpUntil(tester, find.byKey(const Key('task_know')));
    await tester.tap(find.byKey(const Key('task_know')));
    await pumpUntil(tester, find.byKey(const Key('task_title_field')));
    await tester.enterText(
      find.byKey(const Key('task_title_field')),
      'Umzug organisieren',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('handoff_page')));
  }

  testWidgets('die Antwort aus Claude landet als Vorschlag im Ablauf', (
    tester,
  ) async {
    await askInTask(tester);

    await tapOn(tester, 'handoff_share');
    expect(claude.shared, contains('Umzug organisieren'));
    expect(claude.shared, contains('Mikroschritte'));

    clipboard = '1. Kartons besorgen\n2. Kündigung schreiben';
    await tapOn(tester, 'handoff_paste');
    await tapOn(tester, 'handoff_done');

    await pumpUntil(tester, find.byKey(const Key('ai_suggestion_1')));
    expect(find.text('Kartons besorgen'), findsOneWidget);
  });

  testWidgets('die kopierte Frage gilt nicht als Antwort', (tester) async {
    await askInTask(tester);

    await tapOn(tester, 'handoff_open');
    expect(claude.opened, 1);
    expect(clipboard, contains('Umzug organisieren'));

    await tapOn(tester, 'handoff_paste');
    expect(find.textContaining('Das ist noch die Frage'), findsOneWidget);
  });

  testWidgets('geht das Teilen nicht auf, wird das gesagt', (tester) async {
    claude.works = false;
    await askInTask(tester);

    await tapOn(tester, 'handoff_share');
    expect(find.byKey(const Key('handoff_message')), findsOneWidget);
  });

  testWidgets('Abbrechen führt ruhig in den Ablauf zurück', (tester) async {
    await askInTask(tester);

    await tapOn(tester, 'handoff_cancel');
    await pumpUntil(tester, find.byKey(const Key('ai_error')));
    expect(find.textContaining('dann ohne'), findsOneWidget);
    expect(find.byKey(const Key('ai_ask')), findsOneWidget);
    // Abbrechen ist kein Ausfall – also auch kein Angebot für ein Konto.
    expect(find.byKey(const Key('ai_access_hint')), findsNothing);
  });

  group('Einstellungen', () {
    late CustomEndpointAccount account;

    Future<void> pumpPage(WidgetTester tester) async {
      account = CustomEndpointAccount(store: InMemoryCustomEndpointStore());
      final services = AppServices.from(database, customAi: account);
      await tester.pumpWidget(
        AppScope(
          services: services,
          child: const MaterialApp(home: AiEndpointPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Claude mit Schlüssel ist vorausgewählt und ausgefüllt', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('endpoint_key')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('https://api.anthropic.com/v1'), findsOneWidget);
      expect(find.text('claude-haiku-5-5'), findsOneWidget);
    });

    testWidgets('die Claude-App bleibt wählbar und braucht keine Felder', (
      tester,
    ) async {
      await pumpPage(tester);
      await tapOn(tester, 'endpoint_kind_claude_app');
      expect(find.byKey(const Key('endpoint_key')), findsNothing);

      await tapOn(tester, 'endpoint_connect');
      expect(account.endpoint, CustomAiEndpoint.claudeApp);
    });
  });
}
