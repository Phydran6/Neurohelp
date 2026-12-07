import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../../../core/history/domain/history_entry.dart';
import '../../../shared/widgets/big_action_button.dart';
import '../../../shared/widgets/history_check.dart';
import '../../../core/logging/app_logger.dart';
import '../../capture/domain/capture.dart';
import '../../history/presentation/resume_entry.dart';
import 'task_steps_page.dart';

/// Der Einstieg in „Aufgabe sortieren" (Konzept, Abschnitt 11, Schritt 1).
///
/// **Historie zuerst.** Bevor der User irgendetwas eingibt, schaut die App
/// nach, ob schon etwas angefangen ist – und sagt auch, wenn sie nichts
/// gefunden hat. Er soll sich nichts merken müssen.
class TaskStartPage extends StatefulWidget {
  const TaskStartPage({super.key});

  @override
  State<TaskStartPage> createState() => _TaskStartPageState();
}

class _TaskStartPageState extends State<TaskStartPage> {
  List<HistoryEntry> _open = const [];

  /// Vorschläge aus anderen Apps (docs/APP-EINGANG.md). Leer, wenn das
  /// Lesen aus ist – dann sieht man von alledem nichts.
  List<CapturedItem> _suggestions = const [];
  HistoryCheckState _check = HistoryCheckState.running;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) unawaited(_load());
  }

  Future<void> _load() async {
    final services = AppScope.of(context);
    // Erst abholen, was aus anderen Apps kam: Apps im Modus „gleich als
    // Aufgabe" werden dabei zu Aufgaben und stehen dann unten bei den
    // offenen. Ein Fehler hier darf den Historie-Check nie aufhalten.
    var suggestions = const <CapturedItem>[];
    try {
      suggestions = await services.captureInbox.sync();
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'Vorschläge aus anderen Apps nicht lesbar',
        scope: 'capture',
        error: error,
        stackTrace: stackTrace,
      );
    }
    final open = await services.history.openEntries(
      feature: HistoryFeature.task,
    );
    if (!mounted) return;
    setState(() {
      _suggestions = suggestions;
      _open = open;
      _loaded = true;
      _check = open.isEmpty && suggestions.isEmpty
          ? HistoryCheckState.empty
          : HistoryCheckState.found;
    });
  }

  /// Zurück in eine liegengebliebene Aufgabe.
  ///
  /// Über [ResumeEntry] statt direkt in den Fokus-Modus: Eine Aufgabe, die
  /// beim Anlegen abgebrochen wurde, hat keine Schritte. Der Fokus-Modus
  /// hätte dann nichts zu zeigen und meldete „alles erledigt" – für eine
  /// Aufgabe, an der nie jemand etwas getan hat. Sie gehört ans Zerlegen.
  Future<void> _openExisting(HistoryEntry entry) async {
    final blocked = await ResumeEntry.open(context, entry);
    if (!mounted) return;

    if (blocked != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ResumeEntry.describe(blocked)),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    unawaited(_load());
  }

  /// Ein Vorschlag wird eine Aufgabe – und geht gleich ans Zerlegen.
  Future<void> _acceptSuggestion(CapturedItem item) async {
    final services = AppScope.of(context);
    final entryId = await services.captureInbox.accept(item);
    final entry = await services.history.entryById(entryId);
    if (!mounted || entry == null) return;
    await _openExisting(entry);
  }

  Future<void> _dismissSuggestion(CapturedItem item) async {
    setState(() {
      _suggestions = [
        for (final s in _suggestions)
          if (s.id != item.id) s,
      ];
    });
    await AppScope.of(context).captureInbox.dismiss(item);
  }

  Future<void> _startNew() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const TaskStepsPage()));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Aufgabe sortieren')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HistoryCheckHeader(state: _check),
              if (_open.isNotEmpty || _suggestions.isNotEmpty) ...[
                const SizedBox(height: 4),
                Expanded(
                  child: ListView(
                    children: [
                      if (_suggestions.isNotEmpty) ...[
                        _SuggestionHeader(count: _suggestions.length),
                        for (final item in _suggestions.take(20))
                          _SuggestionTile(
                            key: Key('task_suggestion_${item.id}'),
                            item: item,
                            onAccept: () => _acceptSuggestion(item),
                            onDismiss: () => _dismissSuggestion(item),
                          ),
                        const SizedBox(height: 16),
                      ],
                      for (final entry in _open) ...[
                        HistoryEntryTile(
                          key: Key('task_open_${entry.id}'),
                          entry: entry,
                          onTap: () => _openExisting(entry),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ] else
                const Spacer(),
              BigActionButton(
                key: const Key('task_new'),
                label: 'Neue Aufgabe',
                icon: Icons.add,
                onPressed: _startNew,
              ),
              if (_open.isEmpty && _suggestions.isEmpty) const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuggestionHeader extends StatelessWidget {
  const _SuggestionHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        count == 1
            ? 'Aus deinen Apps kam etwas, das eine Aufgabe sein könnte:'
            : 'Aus deinen Apps kamen $count Sachen, die Aufgaben sein könnten:',
        key: const Key('task_suggestions_header'),
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Ein Vorschlag: antippen macht eine Aufgabe daraus, wegwischen verwirft
/// ihn. Ohne Zähler, ohne „ungelesen" – ein liegengebliebener Vorschlag ist
/// kein Versäumnis.
class _SuggestionTile extends StatelessWidget {
  const _SuggestionTile({
    required this.item,
    required this.onAccept,
    required this.onDismiss,
    super.key,
  });

  final CapturedItem item;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dismissible(
      key: ValueKey('dismiss_${item.id}'),
      onDismissed: (_) => onDismiss(),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          title: Text(
            item.taskTitle(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            item.appLabel ?? item.packageName,
            style: theme.textTheme.bodySmall,
          ),
          onTap: onAccept,
          trailing: IconButton(
            tooltip: 'Keine Aufgabe',
            icon: const Icon(Icons.close),
            onPressed: onDismiss,
          ),
        ),
      ),
    );
  }
}
