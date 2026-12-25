import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/widgets/big_action_button.dart';
import '../../../shared/widgets/text_context_menu.dart';
import '../domain/claude_app.dart';

/// Frage hinüber in die Claude-App, Antwort zurück (Konzept, Abschnitt 17a).
///
/// Schließt mit dem Antworttext – oder mit `null`, wenn der User zurückgeht.
class AiHandoffPage extends StatefulWidget {
  const AiHandoffPage({required this.prompt, required this.app, super.key});

  final String prompt;
  final ClaudeApp app;

  @override
  State<AiHandoffPage> createState() => _AiHandoffPageState();
}

class _AiHandoffPageState extends State<AiHandoffPage> {
  final _answer = TextEditingController();
  String? _message;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  void _say(String? message) {
    if (mounted) setState(() => _message = message);
  }

  Future<void> _share(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;

    final opened = await widget.app.share(widget.prompt, origin: origin);
    _say(
      opened
          ? null
          : 'Das Teilen ging gerade nicht auf. Nimm den Knopf darunter.',
    );
  }

  Future<void> _copyAndOpen() async {
    await Clipboard.setData(ClipboardData(text: widget.prompt));
    final opened = await widget.app.open();
    _say(
      opened
          ? 'Die Frage ist kopiert. Füg sie in Claude ein und schick sie ab.'
          : 'Die Frage ist kopiert. Claude ging nicht von selbst auf – öffne '
                'die App kurz von Hand und füg sie dort ein.',
    );
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = data?.text?.trim() ?? '';

    if (text.isEmpty) {
      _say('In der Zwischenablage ist gerade kein Text.');
      return;
    }
    // Nach „Kopieren und öffnen" liegt dort noch die Frage selbst.
    if (text == widget.prompt.trim()) {
      _say('Das ist noch die Frage. Kopier in Claude die Antwort.');
      return;
    }
    setState(() {
      _answer.text = text;
      _message = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Claude fragen')),
      body: SafeArea(
        child: ListView(
          key: const Key('handoff_page'),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            Text('1. Frage weitergeben', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Die Frage ist fertig. Wähl gleich „Claude" aus und schick sie '
              'dort ab.',
              style: quiet,
            ),
            const SizedBox(height: 16),
            Builder(
              builder: (buttonContext) => BigActionButton(
                key: const Key('handoff_share'),
                label: 'An Claude weitergeben',
                onPressed: () => unawaited(_share(buttonContext)),
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('handoff_open'),
              onPressed: () => unawaited(_copyAndOpen()),
              child: const Text(
                'Claude steht nicht dabei? Kopieren und öffnen',
                textAlign: TextAlign.center,
              ),
            ),
            // Was das Gerät verlässt, soll man vorher sehen können.
            ExpansionTile(
              key: const Key('handoff_prompt'),
              tilePadding: EdgeInsets.zero,
              title: Text('Was Claude bekommt', style: quiet),
              children: [SelectableText(widget.prompt, style: quiet)],
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(
                _message!,
                key: const Key('handoff_message'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text('2. Antwort zurückholen', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Kopier Claudes Antwort und komm hierher zurück. Diese Seite '
              'wartet so lange.',
              style: quiet,
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('handoff_paste'),
              onPressed: () => unawaited(_paste()),
              icon: const Icon(Icons.content_paste),
              label: const Text('Antwort einfügen'),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('handoff_answer'),
              contextMenuBuilder: noScanContextMenu,
              controller: _answer,
              minLines: 3,
              maxLines: 10,
              decoration: const InputDecoration(
                labelText: 'Antwort',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: _answer,
              builder: (context, _) => FilledButton(
                key: const Key('handoff_done'),
                onPressed: _answer.text.trim().isEmpty
                    ? null
                    : () => Navigator.of(context).pop(_answer.text.trim()),
                child: const Text('Weiter damit'),
              ),
            ),
            TextButton(
              key: const Key('handoff_cancel'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Doch nicht'),
            ),
          ],
        ),
      ),
    );
  }
}
