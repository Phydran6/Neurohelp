import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../logging/app_logger.dart';

/// Hält den Inhalt aus der App-Übersicht von Android heraus.
///
/// Das geht nur nativ: Android fotografiert das Fenster selbst, und zwar zu
/// einem Zeitpunkt, den Flutter nicht kennt. Auf iOS deckt die App sich
/// stattdessen selbst ab (siehe `LockGate`).
abstract final class ScreenPrivacy {
  static const _channel = MethodChannel('neurohelp/privacy');

  static Future<void> hideFromRecents({required bool hidden}) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<void>('hideFromRecents', hidden);
    } on MissingPluginException {
      // Kein nativer Teil da, etwa im Test.
    } on PlatformException catch (error, stackTrace) {
      // Die Vorschau ist Beiwerk; daran darf der Start nicht scheitern.
      AppLogger.error(
        'Vorschau in der App-Übersicht nicht umgestellt',
        scope: 'security',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
