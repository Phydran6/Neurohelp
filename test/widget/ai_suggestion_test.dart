import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:neurohelp/core/ai/ai_client.dart';
import 'package:neurohelp/core/ai/openrouter/openrouter_account.dart';
import 'package:neurohelp/core/ai/openrouter/openrouter_api.dart';
import 'package:neurohelp/core/ai/openrouter/openrouter_key.dart';
import 'package:neurohelp/core/ai/openrouter/openrouter_key_store.dart';
import 'package:neurohelp/core/ai/openrouter/openrouter_login.dart';
import 'package:neurohelp/core/db/app_database.dart';
import 'package:neurohelp/core/di/app_services.dart';
import 'package:neurohelp/core/settings/app_settings.dart';
import 'package:neurohelp/features/settings/presentation/settings_page.dart';
import 'package:neurohelp/features/tasks/presentation/task_steps_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// KI mit fester Antwort.
class _ScriptedAi implements AiClient {
  _ScriptedAi({required this.answer});

  final String answer;

  /// Der Schalter aus den Einstellungen zieht das nach.
  bool enabled = true;

  AiTask? lastTask;
  String? lastInput;
  AiTone? lastTone;

  @override
  bool get isEnabled => enabled;

  @override
  void setEnabled({required bool enabled}) => this.enabled = enabled;

  @override
  Future<void> probe() async {}

  @override
  Future<String> run(
    AiTask task, {
    required String input,
    AiTone tone = AiTone.locker,
  }) async {
    lastTask = task;
    lastInput = input;
    lastTone = tone;
    return answer;
  }
}

/// KI, die gerade nicht erreichbar ist.
class _BrokenAi implements AiClient {
  _BrokenAi({this.accessHelps = true});

  final bool accessHelps;

  @override
  bool get isEnabled => true;

  @override
  void setEnabled({required bool enabled}) {}

  @override
  Future<void> probe() async => throw const AiUnavailableException('kein Netz');

  @override
  Future<String> run(
    AiTask task, {
    required String input,
    AiTone tone = AiTone.locker,
  }) async => throw AiUnavailableException(
    'Die KI ist gerade weg.',
    accessHelps: accessHelps,
  );
}

/// Ein Browser, der sofort mit einem Code zurückkommt – oder abbricht.
class _FakeLogin implements OpenRouterLogin {
  _FakeLogin({required this.succeeds});

  final bool succeeds;

  @override
  Future<Uri?> authorize(Uri url, {required String callbackScheme}) async =>
      succeeds ? Uri.parse('neurohelp://openrouter?code=CODE') : null;
}

/// Der Moment der KI-Hilfe innerhalb eines Ablaufs.
///
/// Anlass: Der KI-Schalter ließ sich umlegen, aber in der App passierte
/// danach nichts – es gab schlicht keine Stelle, an der die KI etwas tat.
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

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    int tries = 40,
  }) async {
    for (var attempt = 0; attempt < tries; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.pump(const Duration(milliseconds: 32));
    }
    fail('Nicht gefunden: $finder');
  }

  /// Dienste mit eingeschalteter KI.
  ///
  /// Der Schalter muss auch in den Einstellungen stehen: Der KI-Client zieht
  /// ihn bei jeder Änderung nach – genau deshalb wirkt er zur Laufzeit.
  Future<AppServices> withAi(AiClient ai) async {
    final services = AppServices.from(database, ai: ai);
    await services.settings.setAiEnabled(enabled: true);
    return services;
  }

  Future<void> pumpSteps(WidgetTester tester, AppServices services) async {
    await tester.pumpWidget(
      AppScope(
        services: services,
        child: const MaterialApp(home: TaskStepsPage()),
      ),
    );
    // Der Einstieg fragt zuerst, ob man es noch weiß. Hier geht es um die
    // KI-Hilfe danach.
    await pumpUntil(tester, find.byKey(const Key('task_know')));
    await tester.tap(find.byKey(const Key('task_know')));
    await pumpUntil(tester, find.byKey(const Key('task_title_field')));
  }

  testWidgets('ohne KI gibt es den Block gar nicht', (tester) async {
    final services = AppServices.from(database);
    await pumpSteps(tester, services);

    // Jeder Ablauf muss ohne KI vollständig funktionieren.
    expect(find.byKey(const Key('ai_box')), findsNothing);
  });

  testWidgets('mit KI landen die Vorschläge in der Auswahlliste', (
    tester,
  ) async {
    final ai = _ScriptedAi(
      answer: '1. Kartons besorgen\n2. Kündigung schreiben',
    );
    final services = await withAi(ai);
    await pumpSteps(tester, services);

    await tester.enterText(
      find.byKey(const Key('task_title_field')),
      'Umzug organisieren',
    );
    await tester.pump();

    expect(find.byKey(const Key('ai_box')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('ai_suggestion_0')));

    expect(ai.lastTask, AiTask.splitTask);
    expect(ai.lastInput, 'Umzug organisieren');
    expect(find.text('Kartons besorgen'), findsOneWidget);

    // Übernommen wird nur, was der User antippt.
    expect(find.byKey(const Key('task_step_0')), findsNothing);
    await tester.tap(find.byKey(const Key('ai_accept_all')));
    await pumpUntil(tester, find.byKey(const Key('task_step_1')));
  });

  testWidgets('ein einzelner Vorschlag lässt sich übernehmen', (tester) async {
    final services = await withAi(
      _ScriptedAi(answer: '- Kartons besorgen\n- Kündigung schreiben'),
    );
    await pumpSteps(tester, services);

    await tester.enterText(
      find.byKey(const Key('task_title_field')),
      'Umzug organisieren',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('ai_suggestion_1')));

    await tester.tap(find.byKey(const Key('ai_suggestion_1')));
    await pumpUntil(tester, find.byKey(const Key('task_step_0')));

    expect(find.byKey(const Key('task_step_1')), findsNothing);
  });

  testWidgets('ohne Titel fragt die KI erst gar nicht', (tester) async {
    final ai = _ScriptedAi(answer: 'egal');
    final services = await withAi(ai);
    await pumpSteps(tester, services);

    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('ai_error')));

    expect(ai.lastTask, isNull);
  });

  testWidgets('eine unerreichbare KI stoppt den Ablauf nicht', (tester) async {
    final services = await withAi(_BrokenAi());
    await pumpSteps(tester, services);

    await tester.enterText(
      find.byKey(const Key('task_title_field')),
      'Umzug organisieren',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('ai_error')));

    // Kein Fehler des Users – und der Weg ohne KI steht weiter offen.
    expect(find.text('Die KI ist gerade weg.'), findsOneWidget);
    expect(find.byKey(const Key('task_step_field')), findsOneWidget);
  });

  testWidgets('der gewählte Ton geht an die KI mit', (tester) async {
    final ai = _ScriptedAi(answer: 'Kartons besorgen');
    final services = await withAi(ai);
    await services.settings.setTone(AiTone.sachlich);

    await pumpSteps(tester, services);
    await tester.enterText(
      find.byKey(const Key('task_title_field')),
      'Umzug organisieren',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai_ask')));
    await pumpUntil(tester, find.byKey(const Key('ai_suggestion_0')));

    expect(ai.lastTone, AiTone.sachlich);
  });

  group('Hinweis auf den eigenen Zugang', () {
    Future<AppServices> broken({
      bool loginSucceeds = true,
      OpenRouterKey? stored,
      bool accessHelps = true,
    }) async {
      final account = OpenRouterAccount(
        store: InMemoryOpenRouterKeyStore(stored),
        api: OpenRouterApi(
          client: MockClient(
            (request) async => http.Response(
              request.url.path.endsWith('/auth/keys')
                  ? '{"key":"sk-or-v1-frisch"}'
                  : '{"data":{}}',
              200,
            ),
          ),
        ),
        login: _FakeLogin(succeeds: loginSucceeds),
      );
      await account.load();
      final services = AppServices.from(
        database,
        ai: _BrokenAi(accessHelps: accessHelps),
        openRouter: account,
      );
      await services.settings.setAiEnabled(enabled: true);
      return services;
    }

    Future<void> tapOn(WidgetTester tester, String key) async {
      final finder = find.byKey(Key(key));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> askInVain(WidgetTester tester, AppServices services) async {
      await pumpSteps(tester, services);
      await tester.enterText(
        find.byKey(const Key('task_title_field')),
        'Umzug organisieren',
      );
      await tester.pump();
      await tapOn(tester, 'ai_ask');
      await pumpUntil(tester, find.byKey(const Key('ai_error')));
    }

    testWidgets('führt zum Konto und zurück in den Ablauf', (tester) async {
      final services = await broken();
      await askInVain(tester, services);

      await tapOn(tester, 'ai_access_open');
      await tapOn(tester, 'ai_access_connect');
      await pumpUntil(tester, find.textContaining('Verbunden.'));

      expect(services.openRouter.isConnected, isTrue);
      expect(find.byKey(const Key('ai_access_page')), findsNothing);
      expect(find.byKey(const Key('ai_access_hint')), findsNothing);
      // Was schon getippt war, steht noch da.
      expect(find.text('Umzug organisieren'), findsOneWidget);
    });

    testWidgets('Abbrechen und Überspringen sind in Ordnung', (tester) async {
      final services = await broken(loginSucceeds: false);
      await askInVain(tester, services);

      await tapOn(tester, 'ai_access_open');
      await tapOn(tester, 'ai_access_connect');
      expect(find.byKey(const Key('ai_access_message')), findsNothing);

      await tapOn(tester, 'ai_access_skip');
      expect(find.byKey(const Key('ai_access_page')), findsNothing);
      expect(services.openRouter.isConnected, isFalse);
      expect(find.byKey(const Key('task_step_field')), findsOneWidget);
    });

    testWidgets('„Nicht mehr zeigen" gilt dauerhaft', (tester) async {
      final services = await broken();
      await askInVain(tester, services);

      await tapOn(tester, 'ai_access_mute');
      await pumpUntil(tester, find.textContaining('bleibt weg'));
      expect((await services.settings.load()).aiAccessHint, isFalse);

      await tapOn(tester, 'ai_ask');
      await pumpUntil(tester, find.text('Die KI ist gerade weg.'));
      expect(find.byKey(const Key('ai_access_hint')), findsNothing);
    });

    testWidgets('kommt nicht, wenn schon ein Konto verbunden ist', (
      tester,
    ) async {
      final services = await broken(
        stored: const OpenRouterKey(
          value: 'sk-or-v1-da',
          origin: OpenRouterKeyOrigin.login,
        ),
      );
      await askInVain(tester, services);
      expect(find.byKey(const Key('ai_access_hint')), findsNothing);
    });

    testWidgets('kommt nicht, wenn ein Konto nichts ändern würde', (
      tester,
    ) async {
      await askInVain(tester, await broken(accessHelps: false));
      expect(find.byKey(const Key('ai_access_hint')), findsNothing);
    });

    for (final mode in [SettingsMode.guided, SettingsMode.expert]) {
      testWidgets('lässt sich in den Einstellungen schalten (${mode.name})', (
        tester,
      ) async {
        final services = await broken();
        await services.settings.setSettingsMode(mode);
        await tester.pumpWidget(
          AppScope(
            services: services,
            child: const MaterialApp(home: SettingsPage()),
          ),
        );
        await tester.pumpAndSettle();

        final toggle = find.byKey(const Key('ai_access_hint_switch'));
        await tester.scrollUntilVisible(
          toggle,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tapOn(tester, 'ai_access_hint_switch');
        expect(services.settings.current.aiAccessHint, isFalse);
        expect(tester.widget<SwitchListTile>(toggle).value, isFalse);

        await tapOn(tester, 'ai_access_hint_switch');
        expect(services.settings.current.aiAccessHint, isTrue);
      });
    }

    testWidgets('passt bei großer Schrift aufs Telefon', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      // Ein Überlauf lässt den Test von selbst scheitern.
      await askInVain(tester, await broken());
      // Erst jetzt: Hier geht es um den Hinweis, nicht um den Einstieg davor.
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      await tapOn(tester, 'ai_access_open');
      expect(find.byKey(const Key('ai_access_page')), findsOneWidget);
    });
  });
}
