import '../../logging/app_logger.dart';
import '../ai_client.dart';

/// Die KI-Schicht mit ihren Stufen (Konzept, Abschnitt 17a).
///
/// ```
/// Hat der User einen eigenen Zugang verbunden?
///  ├── ja   → nur dieser. Fällt er aus, sagt die App Bescheid.
///  └── nein → die Stufen, die die App mitbringt, der Reihe nach.
/// ```
///
/// **Merksatz: Der Text wechselt nie ungefragt den Empfänger.** Wer seinen
/// eigenen Server einträgt, will oft gerade, dass seine Texte nirgendwo
/// anders landen. Nur unter den mitgebrachten Stufen geht es still weiter.
///
/// In jedem Fall fällt ein Fehler weich: Es kommt eine
/// [AiUnavailableException], und der Ablauf geht seinen lokalen Weg.
class LayeredAiClient implements AiClient {
  LayeredAiClient(
    this._stages, {
    List<OwnAiClient> own = const [],
    bool enabled = false,
  }) : _own = own,
       _enabled = enabled;

  /// Die eigenen Zugänge des Users. Der erste verbundene gilt, allein.
  final List<OwnAiClient> _own;

  /// Was die App mitbringt, in der Reihenfolge, in der versucht wird.
  final List<AiClient> _stages;

  /// Der KI-Schalter aus dem Onboarding. Er steht über allen Stufen.
  bool _enabled;

  @override
  bool get isEnabled =>
      _enabled &&
      (_connected != null || _stages.any((stage) => stage.isEnabled));

  /// Der eigene Zugang, der gerade gilt – auch wenn er nicht mehr angenommen
  /// wird. Sonst ginge der Text nach einer Ablehnung doch woandershin.
  OwnAiClient? get _connected {
    for (final stage in _own) {
      if (stage.isConnected) return stage;
    }
    return null;
  }

  @override
  void setEnabled({required bool enabled}) {
    _enabled = enabled;
    for (final stage in [..._own, ..._stages]) {
      stage.setEnabled(enabled: enabled);
    }
  }

  @override
  Future<void> probe() => _through((stage) => stage.probe());

  @override
  Future<String> run(
    AiTask task, {
    required String input,
    AiTone tone = AiTone.locker,
  }) async {
    try {
      return await _through(
        (stage) => stage.run(task, input: input, tone: tone),
      );
    } on AiCancelledException {
      rethrow;
    } on AiUnavailableException catch (error) {
      if (!_enabled || _connected == null) rethrow;

      throw AiUnavailableException(
        '${error.reason}\n\nDein Text geht nur an deinen eigenen KI-Zugang, an '
        'keinen anderen. Du kannst ohne KI weitermachen oder den Zugang in '
        'den Einstellungen ändern.',
        accessHelps: error.accessHelps,
      );
    }
  }

  /// Fragt den eigenen Zugang, oder sonst die mitgebrachten Stufen der Reihe
  /// nach, und liefert das erste Ergebnis.
  ///
  /// Weitergereicht wird der Grund der **letzten** Stufe: Der ist der
  /// eigentliche Grund, warum es gerade nicht geht. Die Gründe der oberen
  /// Stufen sind Zwischenstationen und stehen im Log.
  Future<T> _through<T>(Future<T> Function(AiClient stage) action) async {
    if (!_enabled) {
      throw const AiUnavailableException('KI ist in den Einstellungen aus.');
    }

    final own = _connected;
    final usable = own != null
        ? [own]
        : _stages.where((stage) => stage.isEnabled).toList();

    if (usable.isEmpty) {
      // Der Schalter steht auf an, aber es gibt nichts, was antworten
      // könnte: kein Backend hinterlegt und kein eigener Zugang verbunden.
      // Das ehrlich zu sagen ist besser als ein stummer Schalter.
      throw const AiUnavailableException(
        'Für diese App ist gerade kein KI-Zugang hinterlegt.',
      );
    }

    AiUnavailableException? last;

    for (final stage in usable) {
      try {
        return await action(stage);
      } on AiCancelledException {
        rethrow;
      } on AiUnavailableException catch (error) {
        last = error;
        AppLogger.info(
          'Stufe ${stage.runtimeType} antwortet nicht: ${error.reason}',
          scope: 'ai',
        );
      } on Object catch (error, stackTrace) {
        // `Object`, nicht nur `Exception`: Auch eine Antwort in unerwarteter
        // Form (TypeError) soll weich fallen, statt den Ablauf mit einem
        // ewigen „Ich denk nach …" stehen zu lassen.
        last = const AiUnavailableException(
          'Die KI hat etwas Unverständliches geantwortet.',
        );
        AppLogger.error(
          'Stufe ${stage.runtimeType} unerwartet gescheitert',
          scope: 'ai',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    throw last ??
        const AiUnavailableException('Die KI ist gerade nicht erreichbar.');
  }
}
