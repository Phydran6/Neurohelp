import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/ai/openrouter/openrouter_account.dart';
import '../../../core/ai/openrouter/openrouter_exception.dart';
import '../../../core/di/app_services.dart';
import '../../../core/settings/app_settings.dart';
import '../../../shared/widgets/big_action_button.dart';
import '../../../shared/widgets/error_details.dart';
import 'ai_endpoint_page.dart';

/// Der kurze Weg zum eigenen KI-Zugang, mitten aus einem Ablauf heraus
/// (Konzept, Abschnitt 17a).
///
/// Bewusst eine eigene Seite statt der Einstellungen: Wer gerade eine Aufgabe
/// zerlegt, soll nicht zwischen Ton, Theme und Sicherung suchen müssen. Ist
/// der Zugang verbunden, schließt sich die Seite mit `true`, und der User ist
/// wieder da, wo er war.
class AiAccessPage extends StatefulWidget {
  const AiAccessPage({super.key});

  @override
  State<AiAccessPage> createState() => _AiAccessPageState();
}

class _AiAccessPageState extends State<AiAccessPage> {
  bool _busy = false;
  String? _message;
  String? _technical;

  Future<void> _connect() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _technical = null;
    });

    try {
      final result = await AppScope.of(context).openRouter.connect();
      if (!mounted) return;
      if (result == OpenRouterConnectResult.connected) {
        Navigator.of(context).pop(true);
        return;
      }
      // Abbrechen ist eine gültige Antwort und keine Meldung wert.
      setState(() => _busy = false);
    } on OpenRouterException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '${error.reason}\n\nDu kannst auch ohne KI weitermachen.';
        _technical = error.technical;
      });
    }
  }

  Future<void> _openEndpoint() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AiEndpointPage()));
    if (!mounted) return;
    if (AppScope.of(context).customAi.endpoint != null) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Eigenes KI-Konto')),
      body: SafeArea(
        child: ListView(
          key: const Key('ai_access_page'),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Text('So geht es', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Text(
              '1. Du tippst auf den Knopf. Dein Browser geht auf.\n'
              '2. Du meldest dich bei OpenRouter an oder legst ein '
              'kostenloses Konto an.\n'
              '3. Du bist wieder hier, und die KI läuft über dein Konto.',
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            BigActionButton(
              key: const Key('ai_access_connect'),
              label: 'Eigenes Konto holen',
              onPressed: _busy ? null : () => unawaited(_connect()),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(
                _message!,
                key: const Key('ai_access_message'),
                style: theme.textTheme.bodyMedium,
              ),
              if (_technical != null) ErrorDetails(technical: _technical!),
            ],
            const SizedBox(height: 24),
            // Der ehrliche Teil gehört vor die Entscheidung, nicht dahinter.
            Text(
              'Was die KI verarbeitet, sieht der Anbieter der KI. Bei '
              'kostenlosen Angeboten wird damit oft weitertrainiert. Alles '
              'andere bleibt auf deinem Handy.',
              style: muted,
            ),
            const SizedBox(height: 16),
            ListTile(
              key: const Key('ai_access_endpoint'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Ich habe schon eine eigene KI'),
              subtitle: const Text(
                'Claude-App, eigener Server oder Schlüssel.',
              ),
              onTap: _busy ? null : () => unawaited(_openEndpoint()),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('ai_access_skip'),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Lieber ohne KI weitermachen'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Der Schalter für den Hinweis – in beiden Einstellungs-Wegen derselbe.
class AiAccessHintSwitch extends StatelessWidget {
  const AiAccessHintSwitch({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final bool value;
  final ValueChanged<AppSettings> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: const Key('ai_access_hint_switch'),
    value: value,
    onChanged: (enabled) async {
      final updated = await AppScope.of(
        context,
      ).settings.setAiAccessHint(enabled: enabled);
      if (context.mounted) onChanged(updated);
    },
    title: const Text('Hinweis auf ein eigenes KI-Konto'),
    subtitle: const Text('Kommt nur, wenn die KI nicht erreichbar ist.'),
    contentPadding: EdgeInsets.zero,
  );
}
