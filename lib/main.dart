import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/startup.dart';
import 'core/account/auth_link.dart';
import 'core/account/data/supabase_account_repository.dart';
import 'core/account/data/unconfigured_account_repository.dart';
import 'core/ai/ai_client.dart';
import 'core/ai/custom/custom_endpoint_account.dart';
import 'core/ai/custom/custom_endpoint_store.dart';
import 'core/ai/data/custom_endpoint_ai_client.dart';
import 'core/ai/data/layered_ai_client.dart';
import 'core/ai/data/openrouter_ai_client.dart';
import 'core/ai/data/supabase_ai_client.dart';
import 'core/ai/openrouter/openrouter_account.dart';
import 'core/ai/openrouter/openrouter_api.dart';
import 'core/ai/openrouter/openrouter_key.dart';
import 'core/ai/openrouter/openrouter_key_store.dart';
import 'core/backup/backup_vault.dart';
import 'core/config/app_config.dart';
import 'core/db/app_database.dart';
import 'core/di/app_services.dart';
import 'core/files/file_opener.dart';
import 'core/files/file_saver.dart';
import 'core/logging/app_logger.dart';
import 'core/logging/diagnostics_log.dart';
import 'core/security/data/device_app_lock.dart';
import 'features/ai_handoff/data/system_claude_app.dart';
import 'features/ai_handoff/presentation/ai_handoff.dart';
import 'features/calls/data/android_overlay_companion.dart';
import 'features/calls/data/url_launcher_call_launcher.dart';
import 'features/calls/domain/call_companion.dart';
import 'features/capture/data/android_capture_bridge.dart';
import 'features/capture/domain/capture.dart';
import 'features/update/data/android_github_updater.dart';
import 'features/update/data/app_store_updater.dart';
import 'features/update/domain/app_updater.dart';
import 'features/messages/data/url_launcher_message_sender.dart';

/// Das Fehlerprotokoll auf dem Gerät (docs/DIAGNOSE.md). Nur Android hat
/// eins; auf iOS gibt es dafür die Absturzberichte von Apple.
final DiagnosticsLog _diagnostics = Platform.isAndroid
    ? const AndroidDiagnosticsLog()
    : const NoDiagnosticsLog();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Als Erstes: Ab hier landet jeder Schritt und jeder Fehler im Protokoll.
  AppLogger.attach(_diagnostics);
  _catchUnhandledErrors();
  AppLogger.info('Flutter läuft, Start beginnt', scope: 'start');

  // Scheitert der Start, sagt die App das – statt stumm auf dem Startbild
  // stehen zu bleiben.
  final services = await guardStartup(
    _openServices,
    onFailure: (error, stackTrace) => runApp(
      StartupFailureApp(
        error: error,
        stackTrace: stackTrace,
        diagnostics: _diagnostics,
        files: const ShareFileSaver(),
      ),
    ),
  );
  if (services == null) return;

  runApp(AppScope(services: services, child: const NeurohelpApp()));
  AppLogger.info('Erstes Bild angefordert', scope: 'start');

  // Nach dem ersten Bild, nicht davor: Updates sind nie so eilig, dass der
  // Start darauf warten müsste.
  unawaited(_startUpdates(services));
  unawaited(services.files.clearLeftovers());
}

/// Fehler, die niemand abfängt, kommen ins Protokoll. Die übliche
/// Behandlung von Flutter bleibt dahinter bestehen.
void _catchUnhandledErrors() {
  final presentError = FlutterError.onError;
  FlutterError.onError = (details) {
    AppLogger.error(
      'Fehler in der Oberfläche',
      scope: 'flutter',
      error: details.exception,
      stackTrace: details.stack,
    );
    presentError?.call(details);
  };

  PlatformDispatcher.instance.onError = (error, stackTrace) {
    AppLogger.error(
      'Unbehandelter Fehler',
      scope: 'dart',
      error: error,
      stackTrace: stackTrace,
    );
    // false: Flutter behandelt ihn danach wie bisher.
    return false;
  };
}

/// Alles, was vor dem ersten Bild stehen muss.
///
/// Jeder Schritt steht im Fehlerprotokoll. Bleibt der Start hängen, zeigt
/// die letzte Zeile, wo.
Future<AppServices> _openServices() async {
  AppConfig.initFromEnvironment();

  // Die Datenbank ist das Rückgrat der App und wird vor dem ersten Bild
  // geöffnet – ohne Historie kann kein Feature starten.
  AppLogger.info('Datenbank wird geöffnet', scope: 'start');
  final database = await AppDatabase.open();
  AppLogger.info('Backend wird verbunden', scope: 'start');
  final client = await _connectBackend();
  AppLogger.info(
    client == null ? 'Ohne Backend, lokal' : 'Backend verbunden',
    scope: 'start',
  );

  // Der eigene KI-Zugang des Users, falls einer auf dem Gerät liegt
  // (Konzept, Abschnitt 17a). Er wird gleich gelesen – vor dem ersten Bild,
  // damit die Einstellungen nicht kurz „nicht verbunden" behaupten.
  final openRouterApi = OpenRouterApi();
  final openRouter = OpenRouterAccount(
    store: const SecureOpenRouterKeyStore(),
    api: openRouterApi,
  );
  AppLogger.info('Gespeicherte KI-Zugänge werden gelesen', scope: 'start');
  await openRouter.load();

  // Der selbst eingetragene Zugang – OpenWebUI im Heimnetz, ein Konto bei
  // OpenAI oder Anthropic. Auch der wird vor dem ersten Bild gelesen.
  final customAi = CustomEndpointAccount(
    store: const SecureCustomEndpointStore(),
  );
  await customAi.load();

  // Der Weg über die Claude-App: Frage hinüber, Antwort zurück.
  final aiHandoff = AiHandoff(app: const SystemClaudeApp());

  final services = AppServices.from(
    database,
    sender: const UrlLauncherMessageSender(),
    dialer: const UrlLauncherCallLauncher(),
    lock: const DeviceAppLock(),
    files: const ShareFileSaver(),
    fileOpener: const SystemFileOpener(),
    vault: const DeviceBackupVault(),
    account: client == null
        ? const UnconfiguredAccountRepository()
        : SupabaseAccountRepository(client),
    openRouter: openRouter,
    customAi: customAi,
    aiHandoff: aiHandoff,
    updater: Platform.isAndroid
        ? const AndroidGithubUpdater()
        : (Platform.isIOS ? AppStoreUpdater() : const NoAppUpdater()),
    companion: Platform.isAndroid
        ? const AndroidOverlayCompanion()
        : const NoCallCompanion(),
    capture: Platform.isAndroid
        ? const AndroidCaptureBridge()
        : const NoCaptureBridge(),
    diagnostics: _diagnostics,
    // Der Schalter kommt gleich aus den Einstellungen. Bis dahin gilt: aus.
    ai: _buildAi(
      backend: client,
      openRouter: openRouter,
      openRouterApi: openRouterApi,
      customAi: customAi,
      aiHandoff: aiHandoff,
    ),
  );

  // Einmal lesen, bevor das erste Bild steht: Danach kennen Startseite,
  // KI-Client und Sperre den gespeicherten Stand.
  AppLogger.info('Einstellungen werden gelesen', scope: 'start');
  await services.settings.load();
  return services;
}

/// Plant die Update-Prüfung mit dem gespeicherten Modus und schaut einmal
/// sofort nach. Fehler bleiben still – die App läuft auch ohne Updates.
Future<void> _startUpdates(AppServices services) async {
  try {
    await services.updater.configure(services.settings.current.updateMode);
    await services.updater.checkInBackground();
  } on Exception catch (error, stackTrace) {
    AppLogger.error(
      'Update-Prüfung ließ sich nicht planen',
      scope: 'update',
      error: error,
      stackTrace: stackTrace,
    );
  }
}

/// Stellt die KI-Schicht mit ihren Stufen zusammen (Konzept, Abschnitt 17a).
///
/// Vier Wege zur KI, in dieser Reihenfolge:
///
///  1. Der **selbst eingetragene** Server – OpenWebUI, Ollama, OpenAI,
///     Anthropic – oder die Übergabe an die Claude-App. Wer sich die Mühe gemacht hat, will ihn auch benutzen.
///  2. Der **eigene OpenRouter-Zugang**, per Login verbunden.
///  3. Der **fertige Zugang**, den wir bezahlen – für alle, die weder zahlen
///     noch etwas einrichten wollen. Fehlt, wenn kein Schlüssel im Build
///     steckt.
///  4. Die **eigene gehostete KI** über Supabase.
///
/// Ist 1 oder 2 verbunden, geht der Text **nur** dorthin – auch wenn der Zugang
/// gerade ausfällt. Still weitergereicht wird nur von 3 nach 4. Bleibt nichts
/// übrig, geht jeder Ablauf seinen lokalen Weg.
///
/// Der Schalter steht überall zunächst auf „aus" – er kommt gleich aus den
/// Einstellungen.
AiClient _buildAi({
  required SupabaseClient? backend,
  required OpenRouterAccount openRouter,
  required OpenRouterApi openRouterApi,
  required CustomEndpointAccount customAi,
  required AiHandoff aiHandoff,
}) {
  final own = <OwnAiClient>[
    CustomEndpointAiClient(
      account: customAi,
      enabled: false,
      handoff: aiHandoff.ask,
    ),
    OpenRouterAiClient(account: openRouter, api: openRouterApi, enabled: false),
  ];
  final stages = <AiClient>[
    if (AppConfig.instance.hasSharedAiKey)
      OpenRouterAiClient(
        account: _sharedAccount(openRouterApi),
        api: openRouterApi,
        enabled: false,
      ),
    if (backend != null) SupabaseAiClient(backend, enabled: false),
  ];

  return LayeredAiClient(stages, own: own);
}

/// Der gemeinsame Zugang als ganz normales Konto.
///
/// Umweg über [OpenRouterAccount], statt einen zweiten Client zu schreiben:
/// Damit gelten für den fertigen Zugang dieselbe Modellauswahl und dieselbe
/// Ausweichlogik wie für einen eigenen. Der Unterschied ist allein, wer
/// bezahlt.
///
/// Dieses Konto taucht in den Einstellungen bewusst **nicht** auf – es ist
/// nichts, was der User verbinden oder trennen könnte.
OpenRouterAccount _sharedAccount(OpenRouterApi api) {
  final key = OpenRouterKey(
    value: AppConfig.instance.openRouterSharedKey,
    origin: OpenRouterKeyOrigin.manual,
  );

  final account = OpenRouterAccount(
    store: InMemoryOpenRouterKeyStore(key),
    api: api,
  );
  // Nicht abwarten: Die Stufe ist erst nutzbar, wenn der Schalter an ist, und
  // bis dahin ist der Schlüssel längst gelesen.
  unawaited(account.load());
  return account;
}

const Duration _backendTimeout = Duration(seconds: 10);

/// Baut die Verbindung zum Backend auf, oder liefert `null`.
///
/// `null` ist kein Fehlerfall: Die App bleibt dann vollständig lokal
/// benutzbar und sagt im Onboarding ruhig, dass es kein Konto gibt.
///
/// Wartet höchstens [_backendTimeout]: Ein Funkloch beim Öffnen darf den
/// Start nicht aufhalten – lokal geht alles auch ohne Konto.
Future<SupabaseClient?> _connectBackend() async {
  final config = AppConfig.instance;
  if (!config.hasBackend) return null;

  try {
    final supabase = await Supabase.initialize(
      url: config.supabaseUrl,
      publishableKey: config.supabaseKey,
      // Der gedachte Weg ist der Code aus der Mail: Den tippt man ab, und er
      // funktioniert auch, wenn der Link im falschen Browser landet. Der
      // Link bleibt der Notausgang – aber nur mit PKCE und nur in der Form,
      // die [isTrustedAuthLink] durchlässt.
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        detectSessionInUriPredicate: isTrustedAuthLink,
      ),
    ).timeout(_backendTimeout);
    return supabase.client;
  } on Object catch (error, stackTrace) {
    // `Object`, nicht nur `Exception`: Auch ein Error aus dem Plugin (etwa
    // eine ungültige Adresse) soll die App lokal weiterlaufen lassen statt
    // den Start abzubrechen.
    AppLogger.error(
      'Backend nicht erreichbar – die App läuft lokal weiter',
      scope: 'backend',
      error: error,
      stackTrace: stackTrace,
    );
    return null;
  }
}
