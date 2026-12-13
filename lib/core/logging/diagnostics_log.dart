import 'dart:async';

import 'package:flutter/services.dart';

/// Das Fehlerprotokoll auf dem Gerät (docs/DIAGNOSE.md).
///
/// Auf Android schreibt der native Teil mit – schon bevor Flutter läuft, und
/// auch bei Abstürzen, bei denen Flutter nie ankommt. Hierüber kommen die
/// Zeilen aus Dart dazu, und der User kann das Ganze weitergeben.
///
/// Nur technische Ereignisse, keine Inhalte. Das Protokoll verlässt das
/// Gerät nur, wenn der User es selbst teilt.
abstract interface class DiagnosticsLog {
  /// Ob es auf dieser Plattform ein Protokoll gibt. Sonst bleibt der
  /// Bereich in der App unsichtbar.
  bool get isAvailable;

  /// Hängt einen fertigen Eintrag an. Wartet nicht und wirft nie – ein
  /// Protokoll, das selbst Fehler erzeugt, wäre schlimmer als keins.
  void write(String level, String scope, String text);

  /// Der ganze Inhalt, das Neueste unten. Leer, wenn nichts da ist.
  Future<String> read();

  /// Der Ordner im Gerätespeicher – für alle, die selbst nachsehen wollen.
  Future<String?> location();

  /// Leert das Protokoll.
  Future<void> clear();
}

/// Plattformen ohne Protokoll (iOS, Tests).
class NoDiagnosticsLog implements DiagnosticsLog {
  const NoDiagnosticsLog();

  @override
  bool get isAvailable => false;

  @override
  void write(String level, String scope, String text) {}

  @override
  Future<String> read() async => '';

  @override
  Future<String?> location() async => null;

  @override
  Future<void> clear() async {}
}

/// Hält alles im Speicher – für Tests.
class MemoryDiagnosticsLog implements DiagnosticsLog {
  MemoryDiagnosticsLog({this.folder = '/protokoll'});

  final String folder;
  final List<String> lines = [];

  @override
  bool get isAvailable => true;

  @override
  void write(String level, String scope, String text) =>
      lines.add('$level [$scope] $text');

  @override
  Future<String> read() async => lines.join('\n');

  @override
  Future<String?> location() async => folder;

  @override
  Future<void> clear() async => lines.clear();
}

/// Android: Die Datei führt der native Teil
/// (`android/.../diagnostics/DiagnosticLog.kt`).
class AndroidDiagnosticsLog implements DiagnosticsLog {
  const AndroidDiagnosticsLog();

  static const _channel = MethodChannel('neurohelp/diagnostics');

  @override
  bool get isAvailable => true;

  @override
  void write(String level, String scope, String text) {
    // Bewusst nicht abgewartet und ohne Log bei Fehlern: Ein Fehler hier
    // würde über AppLogger wieder hier landen.
    unawaited(
      _channel
          .invokeMethod<void>('log', {
            'level': level,
            'scope': scope,
            'text': text,
          })
          .catchError((Object _) {}),
    );
  }

  @override
  Future<String> read() async {
    try {
      return await _channel.invokeMethod<String>('read') ?? '';
    } on PlatformException {
      return '';
    } on MissingPluginException {
      return '';
    }
  }

  @override
  Future<String?> location() async {
    try {
      return await _channel.invokeMethod<String>('location');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } on PlatformException {
      // Dann bleibt es eben stehen.
    } on MissingPluginException {
      // Älterer nativer Teil.
    }
  }
}
