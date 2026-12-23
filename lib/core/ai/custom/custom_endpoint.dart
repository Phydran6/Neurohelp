/// Welche Sprache der Server spricht.
///
/// Zwei reichen für praktisch alles: Fast jeder Anbieter und jede selbst
/// betriebene Oberfläche versteht die OpenAI-Schnittstelle. Anthropic hat
/// eine eigene – und wer ein Claude-Konto hat, soll es benutzen können, ohne
/// vorher einen Übersetzer davorzustellen.
enum CustomEndpointKind {
  /// OpenAI, OpenWebUI, LM Studio, Ollama, Groq, LocalAI, vLLM …
  openAiCompatible,

  /// Anthropic (Claude) mit `x-api-key`. Wird pro Anfrage abgerechnet.
  anthropic,

  /// Die Claude-App des Users, mit seinem Abo oder kostenlosen Konto.
  ///
  /// Keine Schnittstelle, sondern eine Übergabe: Der User fragt selbst in
  /// Claude und bringt die Antwort zurück. Ein Login mit dem Abo oder
  /// Anfragen über dessen Zugangsdaten sind Fremd-Apps nicht erlaubt.
  claudeApp,
}

/// Ein selbst eingetragener KI-Zugang (Konzept, Abschnitt 17a, Expertenweg).
///
/// **Warum es das gibt:** Der Login-Weg über OpenRouter ist für alle da, die
/// nichts einrichten wollen. Wer aber schon eine eigene KI betreibt – ein
/// OpenWebUI im Heimnetz, ein Ollama auf dem Rechner, ein Konto bei OpenAI
/// oder Anthropic –, soll sie benutzen dürfen, statt sich einen zweiten
/// Zugang zuzulegen.
///
/// Der Schlüssel liegt **ausschließlich** im Schlüsselbund des Geräts und
/// geht nie ins Backend. Die Anfragen gehen direkt vom Gerät an den Server,
/// den der User eingetragen hat – ein Umweg über uns wäre nur eine weitere
/// Station, auf der fremde Daten landen.
class CustomAiEndpoint {
  const CustomAiEndpoint({
    required this.kind,
    required this.baseUrl,
    required this.model,
    this.apiKey = '',
  });

  /// Der Zugang über die Claude-App. Adresse und Modell dienen nur der
  /// Ablage; gefragt wird dort nichts von hier aus.
  static const CustomAiEndpoint claudeApp = CustomAiEndpoint(
    kind: CustomEndpointKind.claudeApp,
    baseUrl: 'https://claude.ai',
    model: 'claude-app',
  );

  final CustomEndpointKind kind;

  /// Ob der User die Frage selbst weitergibt, statt dass die App sie schickt.
  bool get isHandoff => kind == CustomEndpointKind.claudeApp;

  /// Die Adresse ohne den Aufruf am Ende, z.B. `https://api.openai.com/v1`.
  final String baseUrl;

  /// Der Modellname, so wie der Server ihn kennt.
  ///
  /// Hier **darf** ein fester Name stehen: Bei OpenRouter verbietet das
  /// Konzept die feste Verdrahtung, weil dort die kostenlosen Modelle
  /// rotieren. Auf einem eigenen Server weiß nur der Betreiber, was
  /// installiert ist – raten wäre hier schlechter als fragen.
  final String model;

  /// Leer erlaubt: Ein Ollama im Heimnetz verlangt oft keinen Schlüssel.
  final String apiKey;

  bool get hasKey => apiKey.trim().isNotEmpty;

  /// Was in den Einstellungen steht – Adresse ohne Schema, plus Modell.
  String get label {
    if (isHandoff) return 'Claude-App mit deinem Konto';
    final host = Uri.tryParse(baseUrl)?.host;
    final where = host == null || host.isEmpty ? baseUrl : host;
    return '$where · $model';
  }

  /// Nur die letzten vier Zeichen des Schlüssels. Der volle Wert gehört
  /// nirgends auf einen Bildschirm.
  String get keyHint {
    final value = apiKey.trim();
    if (value.isEmpty) return 'ohne Schlüssel';
    if (value.length <= 4) return '••••';
    return '••••${value.substring(value.length - 4)}';
  }

  /// Zugang samt Schlüsselhinweis, wo es einen Schlüssel geben kann.
  String get summary => isHandoff ? label : '$label ($keyHint)';

  /// Die vollständige Adresse für eine Anfrage.
  ///
  /// Tolerant gegenüber dem, was Leute eintragen: mit und ohne Schrägstrich
  /// am Ende, und auch dann richtig, wenn jemand die volle Adresse inklusive
  /// Aufruf aus einer Anleitung kopiert hat.
  Uri get completionUrl {
    final trimmed = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final suffix = switch (kind) {
      CustomEndpointKind.openAiCompatible => '/chat/completions',
      CustomEndpointKind.anthropic => '/messages',
      CustomEndpointKind.claudeApp => throw _noRequest,
    };

    if (trimmed.endsWith(suffix)) return Uri.parse(trimmed);
    return Uri.parse('$trimmed$suffix');
  }

  static UnsupportedError get _noRequest =>
      UnsupportedError('Die Claude-App hat keine Schnittstelle.');

  /// Ob die Eingaben überhaupt einen Versuch wert sind.
  ///
  /// Wird **vor** dem Speichern geprüft. Ein Zugang, der erst mitten in einem
  /// Ablauf als unbrauchbar auffällt, ist schlimmer als gar keiner.
  String? get problem {
    if (isHandoff) return null;
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return 'Die Adresse sieht nicht nach einer Adresse aus. Sie fängt mit '
          'https:// an, zum Beispiel https://api.openai.com/v1';
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return 'Die Adresse muss mit http:// oder https:// anfangen.';
    }
    // Ohne Verschlüsselung ginge der Schlüssel lesbar durchs Netz. Im
    // eigenen WLAN (Ollama & Co.) ist das vertretbar, draußen nicht.
    if (uri.scheme == 'http' && hasKey && !_isLocalHost(uri.host)) {
      return 'Mit Schlüssel geht es nur über https:// – sonst könnte ihn '
          'unterwegs jemand mitlesen. http:// passt nur im eigenen Netz.';
    }
    if (model.trim().isEmpty) {
      return 'Ohne Modellnamen weiß der Server nicht, wen er fragen soll.';
    }
    if (kind == CustomEndpointKind.anthropic && !hasKey) {
      return 'Anthropic verlangt einen Schlüssel. Er fängt mit sk-ant- an.';
    }
    return null;
  }

  /// Ob eine Adresse im eigenen Gerät oder Heimnetz liegt.
  static bool _isLocalHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '::1' || h.endsWith('.local')) return true;

    // Nur echte IPv4-Adressen. Ein bloßer Blick auf den Anfang hielte auch
    // `10.example.com` für das Heimnetz – und schickte den Schlüssel
    // unverschlüsselt ins Internet.
    final parts = h.split('.').map(_octet).toList();
    if (parts.length != 4 || parts.contains(null)) return false;

    final first = parts[0]!;
    final second = parts[1]!;
    return first == 127 ||
        first == 10 ||
        (first == 192 && second == 168) ||
        (first == 172 && second >= 16 && second <= 31);
  }

  static int? _octet(String text) {
    if (!RegExp(r'^\d{1,3}$').hasMatch(text)) return null;
    final value = int.parse(text);
    return value <= 255 ? value : null;
  }

  Map<String, String> get headers => switch (kind) {
    CustomEndpointKind.openAiCompatible => {
      'Content-Type': 'application/json',
      if (hasKey) 'Authorization': 'Bearer ${apiKey.trim()}',
    },
    CustomEndpointKind.anthropic => {
      'Content-Type': 'application/json',
      'x-api-key': apiKey.trim(),
      // Pflichtfeld bei Anthropic. Ohne das kommt 400 zurück, und die
      // Meldung liest sich wie ein falscher Schlüssel.
      'anthropic-version': '2023-06-01',
    },
    CustomEndpointKind.claudeApp => throw _noRequest,
  };

  Map<String, Object?> requestBody({
    required String system,
    required String input,
  }) => switch (kind) {
    CustomEndpointKind.openAiCompatible => {
      'model': model.trim(),
      'messages': [
        {'role': 'system', 'content': system},
        {'role': 'user', 'content': input},
      ],
    },
    CustomEndpointKind.anthropic => {
      'model': model.trim(),
      // Pflichtfeld bei Anthropic, anders als bei OpenAI. Neuere Modelle
      // denken vor der Antwort nach, und das zählt mit: Zu knapp, und es
      // kommt gar kein Text zurück. Bezahlt wird nur, was wirklich anfällt.
      'max_tokens': 8192,
      'system': system,
      'messages': [
        {'role': 'user', 'content': input},
      ],
    },
    CustomEndpointKind.claudeApp => throw _noRequest,
  };

  CustomAiEndpoint copyWith({
    CustomEndpointKind? kind,
    String? baseUrl,
    String? model,
    String? apiKey,
  }) => CustomAiEndpoint(
    kind: kind ?? this.kind,
    baseUrl: baseUrl ?? this.baseUrl,
    model: model ?? this.model,
    apiKey: apiKey ?? this.apiKey,
  );

  @override
  bool operator ==(Object other) =>
      other is CustomAiEndpoint &&
      other.kind == kind &&
      other.baseUrl == baseUrl &&
      other.model == model &&
      other.apiKey == apiKey;

  @override
  int get hashCode => Object.hash(kind, baseUrl, model, apiKey);
}

/// Was man eintragen kann, mit einem Beispiel dazu.
///
/// Steht in der Oberfläche als Auswahl. Ein leeres Adressfeld mit dem Hinweis
/// „Basis-URL" hilft niemandem – auch keinem Experten.
class CustomEndpointPreset {
  const CustomEndpointPreset({
    required this.id,
    required this.label,
    required this.kind,
    required this.baseUrl,
    required this.model,
    required this.hint,
  });

  final String id;
  final String label;
  final CustomEndpointKind kind;
  final String baseUrl;
  final String model;

  /// Wo der User seinen Schlüssel herbekommt.
  final String hint;

  static const List<CustomEndpointPreset> all = [
    CustomEndpointPreset(
      id: 'anthropic',
      label: 'Anthropic (API-Schlüssel)',
      kind: CustomEndpointKind.anthropic,
      baseUrl: 'https://api.anthropic.com/v1',
      model: 'claude-haiku-5-5',
      hint:
          'Schlüssel und Guthaben gibt es unter platform.claude.com. 1.000 '
          'Anfragen kosten mit diesem Modell grob unter einem Dollar '
          '(Preis von Dezember 2026). Das läuft getrennt von deinem '
          'Claude-Abo. Ein Ausgabenlimit kannst du dort selbst setzen.',
    ),
    CustomEndpointPreset(
      id: 'openai',
      label: 'OpenAI (ChatGPT-Konto)',
      kind: CustomEndpointKind.openAiCompatible,
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-4o-mini',
      hint:
          'Schlüssel unter platform.openai.com/api-keys. Achtung: Ein '
          'ChatGPT-Plus-Abo ist nicht dasselbe – die Schnittstelle wird '
          'getrennt abgerechnet.',
    ),
    CustomEndpointPreset(
      id: 'openwebui',
      label: 'OpenWebUI (eigener Server)',
      kind: CustomEndpointKind.openAiCompatible,
      baseUrl: 'https://deine-adresse/api',
      model: 'llama3.1',
      hint:
          'Schlüssel in OpenWebUI unter Einstellungen → Konto → API-Keys. '
          'Das Gerät muss den Server erreichen können.',
    ),
    CustomEndpointPreset(
      id: 'ollama',
      label: 'Ollama / LM Studio (lokal)',
      kind: CustomEndpointKind.openAiCompatible,
      baseUrl: 'http://192.168.1.10:11434/v1',
      model: 'llama3.1',
      hint:
          'Meist ohne Schlüssel. Ollama muss auf allen Adressen lauschen, '
          'sonst kommt das Telefon nicht heran.',
    ),
    CustomEndpointPreset(
      id: 'claude_app',
      label: 'Claude-App (dein Konto)',
      kind: CustomEndpointKind.claudeApp,
      baseUrl: '',
      model: '',
      hint:
          'Kein Schlüssel nötig, keine Zusatzkosten. Du gibst die Frage mit '
          'einem Tipp an Claude weiter und bringst die Antwort zurück.',
    ),
  ];
}
