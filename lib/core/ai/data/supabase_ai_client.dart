import 'package:supabase_flutter/supabase_flutter.dart';

import '../../logging/app_logger.dart';
import '../ai_client.dart';

/// Der KI-Zugang der App – ausschließlich über die Backend-Funktion
/// `ai-proxy` (Konzept, Abschnitt 17).
///
/// Hier steht bewusst kein Anbieter, kein Modell und kein Prompt. Die App
/// schickt einen Aufgabentyp und bekommt Text zurück. Ein Anbieterwechsel
/// passiert im Backend, nicht hier.
class SupabaseAiClient implements AiClient {
  SupabaseAiClient(this._client, {required bool enabled}) : _enabled = enabled;

  final SupabaseClient _client;
  bool _enabled;

  static const String _functionName = 'ai-proxy';

  @override
  bool get isEnabled => _enabled;

  @override
  void setEnabled({required bool enabled}) => _enabled = enabled;

  @override
  Future<void> probe() async {
    await run(
      AiTask.answerHelp,
      input: 'Verbindungstest. Antworte mit einem kurzen Satz.',
    );
  }

  @override
  Future<String> run(
    AiTask task, {
    required String input,
    AiTone tone = AiTone.locker,
  }) async {
    if (!_enabled) {
      throw const AiUnavailableException('KI ist in den Einstellungen aus.');
    }

    try {
      final response = await _client.functions.invoke(
        _functionName,
        body: {'task': task.wireName, 'input': input, 'tone': tone.name},
      );

      final data = response.data;
      if (data is! Map) {
        throw const AiUnavailableException('Unerwartete Antwort vom Backend.');
      }

      final text = data['text'];
      if (text is! String || text.trim().isEmpty) {
        throw const AiUnavailableException('Die Antwort war leer.');
      }

      return text.trim();
    } on FunctionException catch (error, stackTrace) {
      AppLogger.error(
        'KI-Aufruf fehlgeschlagen (${task.wireName})',
        scope: 'ai',
        error: error,
        stackTrace: stackTrace,
      );

      throw AiUnavailableException(
        accessHelps: error.status != 413,
        switch (error.status) {
          401 => 'Dafür musst du angemeldet sein.',
          413 => 'Der Text ist zu lang für mich. Kürz ihn etwas.',
          429 =>
            'Die KI macht kurz Pause – das waren viele Anfragen. Später geht '
                'es weiter, und ohne sie geht es jetzt schon.',
          _ => 'Die KI ist gerade nicht erreichbar.',
        },
      );
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'KI-Aufruf fehlgeschlagen (${task.wireName})',
        scope: 'ai',
        error: error,
        stackTrace: stackTrace,
      );
      throw const AiUnavailableException('Die KI ist gerade nicht erreichbar.');
    }
  }
}
