import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../../../shared/widgets/big_action_button.dart';
import '../../../shared/widgets/text_context_menu.dart';
import '../domain/call_companion.dart';
import '../domain/call_plan.dart';
import 'companion_choice.dart';

/// Der Anruf selbst und die Nachbereitung (Konzept, Abschnitt 8).
///
/// Die Stichpunkte stehen groß da. Auf Android erscheinen sie zusätzlich
/// als kleines Fenster über der Telefon-App, sobald man dorthin wechselt –
/// samt Notizfeld (Konzept, Abschnitt 8a). Zurück in Neurohelp verschwindet
/// das Fenster wieder, und was dort notiert wurde, steht hier im Notizfeld.
///
/// Auf iOS bleibt es bei diesem Bildschirm; die Notiz wird danach erfasst.
/// Die Live Activity steht noch aus (siehe docs/UPDATES.md → Offen).
class CallActivePage extends StatefulWidget {
  const CallActivePage({required this.planId, super.key});

  final String planId;

  @override
  State<CallActivePage> createState() => _CallActivePageState();
}

class _CallActivePageState extends State<CallActivePage>
    with WidgetsBindingObserver {
  final _note = TextEditingController();

  CallPlan? _plan;
  bool _loading = true;
  bool _called = false;
  bool _finished = false;

  /// Wie begleitet wird. Erst beim Wählen bekannt – dann kommt beim ersten
  /// Anruf einmal die Frage.
  CompanionStyle _style = CompanionStyle.none;
  bool _overlayShown = false;
  CallCompanion? _companion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _companion = AppScope.of(context).companion;
    if (_loading) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Nicht über AppScope.of: In dispose darf kein InheritedWidget mehr
    // gefragt werden.
    if (_overlayShown) unawaited(_companion?.hide());
    _note.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        // Weg zur Telefon-App: Jetzt braucht es das Fenster.
        unawaited(_showOverlay());
      case AppLifecycleState.resumed:
        // Zurück: Fenster weg, Notiz übernehmen.
        unawaited(_takeOverlayNote());
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _showOverlay() async {
    final plan = _plan;
    if (plan == null || !_called || _finished || _overlayShown) return;
    if (_style != CompanionStyle.overlay) return;
    _overlayShown = true;
    final note = _note.text.trim();
    await AppScope.of(context).companion.show(
      plan.copyWith(note: note.isEmpty ? null : note),
      style: _style,
    );
  }

  Future<void> _takeOverlayNote() async {
    if (!_overlayShown) return;
    _overlayShown = false;
    final note = await AppScope.of(context).companion.takeNote();
    if (!mounted) return;
    final typed = note.trim();
    if (typed.isNotEmpty && typed != _note.text.trim()) {
      setState(() => _note.text = typed);
    }
  }

  Future<void> _load() async {
    final plan = await AppScope.of(context).calls.byId(widget.planId);
    if (!mounted || plan == null) return;
    setState(() {
      _plan = plan;
      _called = plan.calledAt != null;
      _loading = false;
    });
  }

  Future<void> _dial() async {
    final plan = _plan;
    if (plan == null) return;

    // Beim ersten Anruf einmal fragen, wie begleitet werden soll. Danach
    // nie wieder – die Wahl steht in den Einstellungen.
    _style = await ensureCompanion(context);
    if (!mounted) return;

    // Schon vor dem Wählen merken: Die App ist weg, bevor `dial`
    // zurückkommt – und genau dann soll das Fenster erscheinen.
    _called = true;
    final services = AppScope.of(context);
    await services.dialer.dial(plan.contactNumber ?? '');
    final updated = await services.calls.markCalled(plan.id);

    if (!mounted) return;
    setState(() {
      _plan = updated;
      _called = true;
    });
  }

  Future<void> _finish({required bool succeeded}) async {
    final plan = _plan;
    if (plan == null) return;

    _finished = true;
    await _takeOverlayNote();
    if (!mounted) return;

    final note = _note.text.trim();
    await AppScope.of(context).calls.finish(
      plan.id,
      succeeded: succeeded,
      note: note.isEmpty ? null : note,
    );

    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = _plan;

    if (_loading || plan == null) {
      return const Scaffold(body: SizedBox.shrink());
    }

    return Scaffold(
      appBar: AppBar(title: Text(plan.contactName ?? plan.category)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (plan.goal != null && plan.goal!.isNotEmpty) ...[
                Text(
                  plan.goal!,
                  key: const Key('call_goal_text'),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 20),
              ],
              Expanded(
                child: ListView(
                  children: [
                    for (var i = 0; i < plan.talkingPoints.length; i++)
                      Padding(
                        key: Key('call_active_point_$i'),
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                plan.talkingPoints[i],
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_called) ...[
                      const SizedBox(height: 8),
                      TextField(
                        key: const Key('call_note'),
                        contextMenuBuilder: noScanContextMenu,
                        controller: _note,
                        maxLines: 3,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Notiz zum Gespräch',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (!_called)
                BigActionButton(
                  key: const Key('call_dial'),
                  label: 'Anruf starten',
                  icon: Icons.call,
                  onPressed: _dial,
                )
              else ...[
                // Nachbereitung: eine Frage, zwei Antworten.
                Text(
                  'Hat es geklappt?',
                  key: const Key('call_outcome_question'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: const Key('call_yes'),
                        onPressed: () => _finish(succeeded: true),
                        child: const Text('Ja'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        key: const Key('call_no'),
                        onPressed: () => _finish(succeeded: false),
                        child: const Text('Nein'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
