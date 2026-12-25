import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'diagnostics_log.dart';
import 'log_redaction.dart';

/// Schweregrad einer Log-Ausgabe.
enum LogLevel { debug, info, warning, error }

/// Schmale Log-Schicht. `print` ist im Projekt verboten (siehe
/// analysis_options.yaml), alles läuft über diese Klasse.
///
/// Wichtig: Es werden **keine** Nutzerinhalte geloggt – nur technische
/// Ereignisse. Die Historie der App ist etwas anderes als dieses Log.
abstract final class AppLogger {
  static const String _defaultName = 'neurohelp';

  /// So viele Stack-Zeilen kommen ins Fehlerprotokoll. Der Rest ist
  /// meistens Flutter-Innenleben und macht die Datei nur lang.
  static const int _stackLines = 20;

  /// So viele Zeichen eines Fehlertexts kommen ins Fehlerprotokoll.
  static const int _maxErrorChars = 2000;

  static DiagnosticsLog _sink = const NoDiagnosticsLog();

  /// Schreibt ab jetzt zusätzlich ins Fehlerprotokoll auf dem Gerät
  /// (docs/DIAGNOSE.md). `developer.log` allein kommt im Release-Build
  /// nirgends an – ohne das bliebe ein Fehler beim User unsichtbar.
  static void attach(DiagnosticsLog sink) => _sink = sink;

  static void debug(String message, {String? scope}) =>
      _log(LogLevel.debug, message, scope: scope);

  static void info(String message, {String? scope}) =>
      _log(LogLevel.info, message, scope: scope);

  static void warning(String message, {String? scope}) =>
      _log(LogLevel.warning, message, scope: scope);

  static void error(
    String message, {
    String? scope,
    Object? error,
    StackTrace? stackTrace,
  }) => _log(
    LogLevel.error,
    message,
    scope: scope,
    error: error,
    stackTrace: stackTrace,
  );

  static void _log(
    LogLevel level,
    String message, {
    String? scope,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (kReleaseMode && level == LogLevel.debug) {
      return;
    }

    _sink.write(
      level.name.toUpperCase(),
      scope ?? 'app',
      formatEntry(message, error: error, stackTrace: stackTrace),
    );

    developer.log(
      message,
      name: scope == null ? _defaultName : '$_defaultName.$scope',
      level: _severity(level),
      error: error,
      stackTrace: stackTrace,
    );
  }

  /// Ein Eintrag fürs Fehlerprotokoll: Meldung, Fehler, gekürzter Stack –
  /// ohne Inhalte, die in Fehlertexten stecken können.
  @visibleForTesting
  static String formatEntry(
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {
    final buffer = StringBuffer(redactForLog(message));
    if (error != null) {
      // Erst filtern, dann kürzen: Ein halbes Token erkennt der Filter nicht.
      var text = redactForLog('$error');
      if (text.length > _maxErrorChars) {
        text = '${text.substring(0, _maxErrorChars)} …';
      }
      buffer.write('\n  ${error.runtimeType}: $text');
    }
    if (stackTrace != null && stackTrace != StackTrace.empty) {
      final lines = '$stackTrace'
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .toList();
      for (final line in lines.take(_stackLines)) {
        buffer.write('\n    $line');
      }
      if (lines.length > _stackLines) {
        buffer.write('\n    … ${lines.length - _stackLines} weitere Zeilen');
      }
    }
    return buffer.toString();
  }

  static int _severity(LogLevel level) => switch (level) {
    LogLevel.debug => 500,
    LogLevel.info => 800,
    LogLevel.warning => 900,
    LogLevel.error => 1000,
  };
}
