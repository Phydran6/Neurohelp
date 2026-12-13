import 'dart:async';

import 'package:flutter/material.dart';

import '../core/config/app_version.dart';
import '../core/files/file_saver.dart';
import '../core/logging/app_logger.dart';
import '../core/logging/diagnostics_log.dart';
import '../core/theme/app_theme.dart';
import '../shared/widgets/diagnostics_export.dart';
import '../shared/widgets/error_details.dart';
import '../shared/widgets/support_contact.dart';
import 'app.dart';

/// So lange darf der Start brauchen, bevor die App sagt, dass etwas klemmt.
///
/// Großzügig, weil ein altes Gerät bei der ersten Migration oder ein
/// langsamer Schlüsselbund Zeit braucht. Gemessen wird nur, was vor dem
/// ersten Bild passiert: Datenbank, gespeicherte Zugänge, Einstellungen.
const Duration startupTimeout = Duration(seconds: 30);

/// Führt den Start aus und fängt alles ab, was ihn scheitern lässt.
///
/// Anlass: Alles vor `runApp` lief ohne Netz. Warf dort irgendetwas (oder
/// kam nie zurück), blieb die App auf dem Startbild stehen, ohne ein Wort.
/// Von außen sah das aus wie „startet nicht“, und nichts deutete auf den
/// Grund.
///
/// Klappt der Start, kommt sein Ergebnis zurück. Sonst wird [onFailure]
/// aufgerufen und es kommt `null` zurück. Auch ein Start, der länger als
/// [timeout] braucht, gilt als gescheitert.
Future<T?> guardStartup<T>(
  Future<T> Function() start, {
  required void Function(Object error, StackTrace stackTrace) onFailure,
  Duration timeout = startupTimeout,
}) async {
  try {
    return await start().timeout(timeout);
  } on Object catch (error, stackTrace) {
    // Bewusst `Object`: Auch ein `Error` (etwa ein StateError aus einem
    // Plugin) darf den Start nicht stumm anhalten.
    AppLogger.error(
      'Die App ließ sich nicht starten',
      scope: 'startup',
      error: error,
      stackTrace: stackTrace,
    );
    onFailure(error, stackTrace);
    return null;
  }
}

/// Was zu sehen ist, wenn der Start gescheitert ist.
///
/// Ruhig, ohne Alarm (Konzept: kein Druck). Sagt, was der User tun kann, und
/// hält die technischen Details zum Kopieren bereit – sonst gibt es beim
/// Melden nichts, womit sich suchen ließe.
///
/// Steht für sich: Die Dienste der App fehlen hier ja gerade. Deshalb eigene
/// MaterialApp, festes Theme und keine Einstellungen.
class StartupFailureApp extends StatelessWidget {
  const StartupFailureApp({
    required this.error,
    required this.stackTrace,
    this.diagnostics = const NoDiagnosticsLog(),
    this.files = const NoFileSaver(),
    super.key,
  });

  final Object error;
  final StackTrace stackTrace;

  /// Das Fehlerprotokoll – hier besonders wichtig, weil darin steht, was vor
  /// dem Fehler passiert ist.
  final DiagnosticsLog diagnostics;
  final FileSaver files;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Neurohelp',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: const [appLocale],
      locale: appLocale,
      home: _StartupFailurePage(
        technical: describeStartupFailure(error, stackTrace),
        diagnostics: diagnostics,
        files: files,
      ),
    );
  }
}

/// Der Text unter „Details“: Version, Art des Fehlers, die ersten Zeilen des
/// Stacks. Kurz genug zum Abschreiben, lang genug zum Finden.
String describeStartupFailure(Object error, StackTrace stackTrace) {
  final kind = error is TimeoutException
      ? 'Der Start hat länger als ${startupTimeout.inSeconds} Sekunden '
            'gedauert.'
      : '${error.runtimeType}: $error';
  final frames = stackTrace
      .toString()
      .split('\n')
      .where((line) => line.trim().isNotEmpty)
      .take(8);

  return [
    'Version: ${AppVersion.label}',
    'Beim Start: $kind',
    ...frames,
  ].join('\n');
}

class _StartupFailurePage extends StatelessWidget {
  const _StartupFailurePage({
    required this.technical,
    required this.diagnostics,
    required this.files,
  });

  final String technical;
  final DiagnosticsLog diagnostics;
  final FileSaver files;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      key: const Key('startup_failure'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Neurohelp kommt gerade nicht in Gang',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Text(
              'Das liegt nicht an dir. Beim Start ist etwas hängen '
              'geblieben. Hier wird nichts gelöscht – deine Einträge bleiben '
              'auf dem Gerät.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 12),
            Text(
              'Meistens hilft es, die App einmal ganz zu schließen und neu zu '
              'öffnen. Wenn nicht: Unter „Details“ steht, was passiert ist. '
              'Das hilft beim Suchen.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            ErrorDetails(technical: technical),
            const SizedBox(height: 24),
            SupportContact(
              title: 'Geht es auch danach nicht?',
              subject: 'Neurohelp startet nicht',
              context_: technical,
            ),
            if (diagnostics.isAvailable) ...[
              const SizedBox(height: 24),
              DiagnosticsExport(
                log: diagnostics,
                files: files,
                showClear: false,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
