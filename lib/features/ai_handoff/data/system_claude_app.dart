import 'dart:ui';

import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/claude_app.dart';

/// Teilen-Blatt und Link des Systems.
///
/// Bewusst kein Link mit vorausgefülltem Text: Für den normalen Chat
/// dokumentiert Anthropic das auf dem Telefon nicht.
class SystemClaudeApp implements ClaudeApp {
  const SystemClaudeApp();

  static final Uri _newChat = Uri.parse('https://claude.ai/new');

  @override
  Future<bool> share(String text, {Rect? origin}) => _try(() async {
    final result = await SharePlus.instance.share(
      ShareParams(text: text, sharePositionOrigin: origin),
    );
    // „Weggewischt" ist kein Fehler, sondern eine Entscheidung.
    return result.status != ShareResultStatus.unavailable;
  });

  @override
  Future<bool> open() =>
      _try(() => launchUrl(_newChat, mode: LaunchMode.externalApplication));

  static Future<bool> _try(Future<bool> Function() action) async {
    try {
      return await action();
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'Übergabe an die Claude-App fehlgeschlagen',
        scope: 'ai',
        error: error,
        stackTrace: stackTrace,
      );
      return false;
    }
  }
}
