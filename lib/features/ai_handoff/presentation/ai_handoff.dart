import 'package:flutter/material.dart';

import '../../../core/ai/ai_client.dart';
import '../domain/claude_app.dart';
import 'ai_handoff_page.dart';

/// Holt eine Antwort aus der Claude-App des Users.
///
/// Die KI-Schicht kennt keinen `BuildContext`. Deshalb liegt der Schlüssel
/// zum Navigator hier; `NeurohelpApp` hängt ihn ein.
class AiHandoff {
  AiHandoff({this.app = const NoClaudeApp()});

  final ClaudeApp app;

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Zeigt die Übergabe und wartet auf die Antwort. `null` heißt: abgebrochen.
  Future<String?> ask(String prompt) {
    final navigator = navigatorKey.currentState;
    if (navigator == null) {
      throw const AiUnavailableException(
        'Die Übergabe an Claude lässt sich gerade nicht öffnen.',
      );
    }
    return navigator.push<String>(
      MaterialPageRoute<String>(
        builder: (_) => AiHandoffPage(prompt: prompt, app: app),
      ),
    );
  }
}
