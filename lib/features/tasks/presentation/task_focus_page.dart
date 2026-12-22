import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/companion/tone_texts.dart';
import '../../../core/di/app_services.dart';
import '../../../shared/widgets/big_action_button.dart';
import '../domain/task_node.dart';

/// Der Fokus-Modus (Konzept, Abschnitt 11, Schritt 3).
///
/// **Der Berg bleibt unsichtbar.** Zu sehen ist immer nur der nächste offene
/// Schritt. Eine Sache fertig, die nächste erscheint. Kein Fortschrittsbalken,
/// keine Liste, die einen erschlägt.
class TaskFocusPage extends StatefulWidget {
  const TaskFocusPage({required this.entryId, required this.title, super.key});

  final String entryId;
  final String title;

  @override
  State<TaskFocusPage> createState() => _TaskFocusPageState();
}

class _TaskFocusPageState extends State<TaskFocusPage> {
  TaskNode? _step;
  bool _loading = true;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) _load();
  }

  Future<void> _load() async {
    final next = await AppScope.of(context).tasks.nextStep(widget.entryId);
    if (!mounted) return;

    setState(() {
      _step = next;
      _done = next == null;
      _loading = false;
    });
  }

  Future<void> _complete() async {
    final step = _step;
    if (step == null) return;

    setState(() => _loading = true);
    await AppScope.of(context).tasks.completeStep(widget.entryId, step.id);
    if (!mounted) return;
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final texts = ToneTexts(AppScope.of(context).settings.current.tone);

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: _loading
              ? const SizedBox.shrink()
              : _done
              ? _AllDone(key: const Key('focus_done'), text: texts.allDone)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Der Schritt steht mittig – und rollt, wenn er nicht
                    // aufs Blatt passt. Vorher hing er zwischen zwei
                    // `Spacer`n: Ein Schritt, wie ihn die KI schreibt („Einen
                    // Satz notieren, mit dem du starten willst, zum
                    // Beispiel: …"), lief bei großer Schrift unten heraus und
                    // nahm den Erledigt-Knopf mit. Genau der eine Bildschirm,
                    // um den es im Fokus-Modus geht.
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, viewport) => SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: viewport.maxHeight,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  texts.nextStepLabel,
                                  key: const Key('focus_label'),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  _step!.title,
                                  key: const Key('focus_step'),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineSmall,
                                ),
                                if (_step!.note != null) ...[
                                  const SizedBox(height: 16),
                                  Text(
                                    _step!.note!,
                                    key: const Key('focus_note'),
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    BigActionButton(
                      key: const Key('focus_complete'),
                      label: 'Erledigt',
                      icon: Icons.check,
                      onPressed: _complete,
                    ),
                    const SizedBox(height: 12),
                    // Ausweg ohne Schuld: Der Vorgang bleibt liegen und
                    // wartet, er mahnt nicht.
                    TextButton(
                      key: const Key('focus_later'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Später weitermachen'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Der Abschluss: kurz Bescheid sagen, dann von selbst Platz machen.
class _AllDone extends StatefulWidget {
  const _AllDone({required this.text, super.key});

  final String text;

  @override
  State<_AllDone> createState() => _AllDoneState();
}

class _AllDoneState extends State<_AllDone> {
  /// Lang genug zum Lesen, kurz genug, um nicht darauf zu warten.
  static const _closeAfter = Duration(seconds: 3);

  late final Timer _close;

  @override
  void initState() {
    super.initState();
    _close = Timer(_closeAfter, () {
      // Nur die eigene Seite schließen. Liegt inzwischen etwas darüber oder
      // ist „Zurück“ schon getippt, träfe `pop` die falsche.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop();
      }
    });
  }

  @override
  void dispose() {
    _close.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Ohne `Center` ist die Spalte nur so breit wie ihr Text und klebt links.
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.check_circle_outline,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 20),
            // Feststellung, kein Lob. Konzept, Abschnitt 4: kein Coach.
            Text(
              widget.text,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 32),
            TextButton(
              key: const Key('focus_done_back'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Zurück'),
            ),
          ],
        ),
      ),
    );
  }
}
