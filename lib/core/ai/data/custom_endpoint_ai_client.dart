import '../ai_client.dart';
import '../ai_prompts.dart';
import '../custom/custom_endpoint_account.dart';

/// Die KI über den selbst eingetragenen Server (Konzept, Abschnitt 17a).
///
/// Steht als **oberste** Stufe über allem anderen: Wer sich die Mühe gemacht
/// hat, seinen eigenen Zugang einzutragen, will auch, dass er benutzt wird.
/// Fällt er aus, wird niemand anderes gefragt (siehe [OwnAiClient]).
class CustomEndpointAiClient implements OwnAiClient {
  CustomEndpointAiClient({
    required CustomEndpointAccount account,
    required bool enabled,
    Future<String?> Function(String prompt)? handoff,
  }) : _account = account,
       _handoff = handoff,
       _enabled = enabled;

  final CustomEndpointAccount _account;
  bool _enabled;

  /// Der Weg über die Claude-App: zeigt die Übergabe und liefert die Antwort,
  /// oder `null`, wenn der User abbricht.
  final Future<String?> Function(String prompt)? _handoff;

  @override
  bool get isConnected => _account.isConnected;

  @override
  bool get isEnabled => _enabled && _account.isConnected;

  @override
  void setEnabled({required bool enabled}) => _enabled = enabled;

  @override
  Future<void> probe() async {
    // Zum Ausprobieren niemanden in eine andere App schicken.
    if (_enabled && (_account.endpoint?.isHandoff ?? false)) return;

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

    final endpoint = _account.endpoint;
    if (endpoint == null) {
      throw const AiUnavailableException('Kein eigener KI-Zugang eingetragen.');
    }

    if (endpoint.isHandoff) {
      return _askByHand(AiPrompts.systemFor(task, tone), input);
    }

    try {
      return await _account.complete(
        endpoint,
        system: AiPrompts.systemFor(task, tone),
        input: input,
      );
    } on CustomEndpointException catch (error) {
      // Den Zugang stehen lassen, auch wenn er abgelehnt wurde: Ein Server im
      // Heimnetz ist unterwegs nun einmal nicht erreichbar. Ihn deswegen
      // wegzuwerfen wäre die schlechtere Überraschung.
      throw AiUnavailableException(error.reason);
    }
  }

  Future<String> _askByHand(String system, String input) async {
    final handoff = _handoff;
    if (handoff == null) {
      throw const AiUnavailableException(
        'Die Übergabe an Claude gibt es hier nicht.',
      );
    }

    final answer = await handoff('$system\n\nDarum geht es:\n$input');
    if (answer == null || answer.trim().isEmpty) {
      throw const AiCancelledException();
    }
    return answer.trim();
  }
}
