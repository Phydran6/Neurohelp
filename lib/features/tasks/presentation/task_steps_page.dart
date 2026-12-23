import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/ai/ai_client.dart';
import '../../../core/di/app_services.dart';
import '../../../core/history/domain/history_entry.dart';
import '../../../shared/widgets/ai_suggestions.dart';
import '../../../shared/widgets/big_action_button.dart';
import '../../../shared/widgets/history_check.dart';
import '../../../shared/widgets/recall_entry.dart';
import '../../capture/domain/capture.dart';
import '../../capture/presentation/open_source_app_button.dart';
import '../../history/presentation/resume_entry.dart';
import '../../../shared/widgets/text_context_menu.dart';
import 'task_focus_page.dart';

/// Eine neue Aufgabe anlegen und selbst zerlegen (Konzept, Abschnitt 11,
/// Weg B).
///
/// Das Anlegen muss sich **smooth anfühlen** – genau hier entsteht sonst die
/// Reibung, die blockiert. Deshalb: ein Feld, Eingabetaste, nächster Punkt.
/// Kein Dialog, kein Speichern-Knopf pro Schritt.
class TaskStepsPage extends StatefulWidget {
  const TaskStepsPage({super.key, this.entryId, this.initialTitle});

  /// Eine Aufgabe, die es schon gibt.
  ///
  /// Der Weg aus der Historie zurück in eine Aufgabe, die beim Anlegen
  /// abgebrochen wurde: Sie steht in der Historie, hat aber keine Schritte –
  /// im Fokus-Modus gäbe es also nichts zu zeigen. Statt sie als leere Hülle
  /// stehen zu lassen, wird hier weiterzerlegt.
  final String? entryId;

  /// Titel, der schon feststeht. Kommt zusammen mit [entryId].
  final String? initialTitle;

  @override
  State<TaskStepsPage> createState() => _TaskStepsPageState();
}

class _TaskStepsPageState extends State<TaskStepsPage> {
  final _titleController = TextEditingController();
  final _stepController = TextEditingController();
  final _stepFocus = FocusNode();
  final _scroll = ScrollController();

  final List<String> _steps = [];
  bool _saving = false;

  /// Die App, aus der die Aufgabe kam. `null` bei selbst angelegten.
  CaptureSource? _source;

  /// Der Einstieg ist überall derselbe: erst die Frage, dann das Feld
  /// (Konzept, Abschnitt 10, Schritt 2 – gilt für alle Features).
  ///
  /// Ausnahme: An einer bestehenden Aufgabe gibt es nichts zu erinnern – sie
  /// ist ja schon gefunden. Dann steht sofort das Feld da.
  late RecallMode _mode = widget.entryId == null
      ? RecallMode.asking
      : RecallMode.typing;
  List<HistoryEntry> _found = const [];
  HistoryCheckState _check = HistoryCheckState.running;

  /// „Warte mal, ich schau kurz für dich." Erst gräbt die App, dann erst
  /// wird der User gefragt.
  Future<void> _digIntoHistory() async {
    setState(() {
      _mode = RecallMode.helping;
      _check = HistoryCheckState.running;
      _found = const [];
    });

    final entries = await AppScope.of(
      context,
    ).history.recentEntries(feature: HistoryFeature.task, limit: 8);
    if (!mounted) return;

    setState(() {
      _found = entries;
      _check = entries.isEmpty
          ? HistoryCheckState.empty
          : HistoryCheckState.found;
    });
  }

  /// Am gefundenen Vorgang weiterarbeiten, statt einen zweiten anzulegen.
  ///
  /// **Das war die Lücke.** Der Historie-Check hat gefunden, was offen war,
  /// und der einzige Weg weiter hieß: Titel übernehmen, neuer Vorgang. Wer
  /// seine angefangene Sache wiedererkannte, bekam eine Kopie davon und
  /// arbeitete garantiert nicht dort weiter, wo er aufgehört hatte.
  Future<void> _resumeFromHistory(HistoryEntry entry) async {
    final blocked = await ResumeEntry.open(context, entry);
    if (!mounted) return;
    if (blocked == null) return;

    // Geht es doch nicht weiter, bleibt der alte Weg: als Vorlage nehmen.
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ResumeEntry.describe(blocked)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Ein Fund wird zum Titel der neuen Aufgabe – der alte Vorgang bleibt.
  void _takeFromHistory(HistoryEntry entry) {
    setState(() {
      _mode = RecallMode.typing;
      _titleController.text = entry.title;
    });
  }

  @override
  void initState() {
    super.initState();
    final title = widget.initialTitle;
    // Der Platzhalter aus einem abgebrochenen Ablauf ist kein Titel – er
    // gehört nicht ins Feld, sonst steht er gleich wieder als Thema da.
    if (title != null && title != kUnknownTopic) _titleController.text = title;
  }

  bool _sourceRequested = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final entryId = widget.entryId;
    if (entryId == null || _sourceRequested) return;
    _sourceRequested = true;
    unawaited(_loadSource(entryId));
  }

  Future<void> _loadSource(String entryId) async {
    final source = await AppScope.of(context).captureInbox.sourceOf(entryId);
    if (!mounted || source == null) return;
    setState(() => _source = source);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _stepController.dispose();
    _stepFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _addStep() {
    final text = _stepController.text.trim();
    if (text.isEmpty) return;

    setState(() {
      _steps.add(text);
      _stepController.clear();
    });
    // Direkt weitertippen können, ohne erneut ins Feld zu tippen.
    _stepFocus.requestFocus();
  }

  /// Übernimmt einen KI-Vorschlag. Doppelte fliegen still raus – die Liste
  /// soll nicht durch zweimaliges Tippen wachsen.
  void _acceptSuggestions(List<String> suggestions) {
    setState(() {
      for (final suggestion in suggestions) {
        if (!_steps.contains(suggestion)) _steps.add(suggestion);
      }
    });
    // Die eigene Liste steht unter dem KI-Block. Ohne diesen Sprung landet
    // der übernommene Schritt außerhalb des Sichtbaren – und der Tipp sieht
    // wieder folgenlos aus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      unawaited(
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  /// Die Zerlegung ist freiwillig.
  ///
  /// Vorher hing der Knopf an `_steps.isNotEmpty`: Wer nur wusste, worum es
  /// geht, kam nicht weiter – der Knopf blieb grau, ohne zu sagen warum. Genau
  /// das war die Rückmeldung aus dem Test. Es genügt jetzt, dass das Thema
  /// dasteht, oder dass der User ausdrücklich gesagt hat, dass er es nicht
  /// weiß.
  bool get _canStart =>
      _titleController.text.trim().isNotEmpty || _mode == RecallMode.helping;

  /// Was am Ende wirklich als Schritte in die Datenbank geht.
  ///
  /// Zwei Fallen, beide aus dem Test gemeldet. Erstens: Wer den letzten
  /// Schritt tippt und direkt auf „Los geht's" drückt, verlor ihn – das
  /// Hinzufügen war ja nie gedrückt. Zweitens: Ohne jeden Schritt stünde im
  /// Fokus-Modus sofort „alles erledigt", weil es nichts zu tun gäbe. Dann
  /// ist die Aufgabe selbst der eine Schritt.
  ///
  /// Steht nicht einmal ein Thema fest, taugt der Platzhalter aus der
  /// Historie nicht als Schritt („Noch ohne Thema" kann niemand tun). Dann
  /// ist Herausfinden, worum es geht, der erste Schritt – und das ist er für
  /// jemanden, der gerade feststeckt, ohnehin.
  List<String> _stepsToSave(String title) {
    final steps = [..._steps];

    final pending = _stepController.text.trim();
    if (pending.isNotEmpty && !steps.contains(pending)) steps.add(pending);

    if (steps.isNotEmpty) return steps;
    return [title == kUnknownTopic ? 'Herausfinden, worum es geht' : title];
  }

  Future<void> _start() async {
    if (!_canStart || _saving) return;
    setState(() => _saving = true);

    final services = AppScope.of(context);
    final tasks = services.tasks;
    final typed = _titleController.text.trim();
    final title = typed.isEmpty ? kUnknownTopic : typed;

    // Eine bestehende Aufgabe wird weiterzerlegt, keine zweite angelegt.
    // Sonst stünden nach dem Weitermachen aus der Historie zwei gleich
    // heißende Vorgänge nebeneinander.
    final existing = widget.entryId;
    final entryId = existing ?? await tasks.createTask(title);
    if (existing != null && typed.isNotEmpty && typed != widget.initialTitle) {
      await services.history.rename(existing, title);
    }
    await tasks.addSteps(entryId, titles: _stepsToSave(title));

    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TaskFocusPage(entryId: entryId, title: title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.entryId == null ? 'Neue Aufgabe' : 'Aufgabe weiter zerlegen',
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: _mode == RecallMode.asking
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    RecallChoice(
                      prefix: 'task',
                      onKnow: () => setState(() => _mode = RecallMode.typing),
                      onHelp: () => unawaited(_digIntoHistory()),
                    ),
                    const Spacer(),
                  ],
                )
              // Alles auf einer Liste, die scrollt; nur der große Knopf
              // bleibt stehen. Vorher stand der KI-Block starr über einem
              // `Expanded`: Sobald die KI mehr als zwei Vorschläge lieferte,
              // drückte er die Schritt-Liste auf null Höhe. Der übernommene
              // Schritt wurde dann gar nicht mehr gebaut – für den User
              // „passiert beim Übernehmen nichts", und scrollen ging auch
              // nicht, weil es nichts zu scrollen gab.
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ListView(
                        controller: _scroll,
                        children: [
                          TextField(
                            key: const Key('task_title_field'),
                            contextMenuBuilder: noScanContextMenu,
                            controller: _titleController,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Worum geht es?',
                              hintText: 'Zum Beispiel: Umzug organisieren',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                          // Noch mal nachlesen, worum es ging, bevor man es
                          // zerlegt. Was hier schon steht, bleibt stehen.
                          if (_source case final source?) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: OpenSourceAppButton(source: source),
                            ),
                          ],
                          const SizedBox(height: 28),
                          Text(
                            'Was gehört dazu?',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          // Ausdrücklich freiwillig. Wer die Zerlegung nicht
                          // will oder gerade nicht kann, soll nicht vor einem
                          // grauen Knopf sitzen und raten, was fehlt.
                          Text(
                            'Musst du nicht. Du kannst auch einfach anfangen.',
                            key: const Key('task_steps_optional'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            key: const Key('task_step_field'),
                            contextMenuBuilder: noScanContextMenu,
                            controller: _stepController,
                            focusNode: _stepFocus,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              hintText: 'Ein kleiner Schritt',
                            ),
                            onChanged: (_) => setState(() {}),
                            onSubmitted: (_) => _addStep(),
                          ),
                          const SizedBox(height: 8),
                          // Beschrifteter Knopf statt eines kleinen Pluses im
                          // Feld – bei den Terminen hat sich das schon
                          // bewährt. Das Plus war da, aber es wurde nicht als
                          // „hinzufügen" gelesen: Der Test meldete „kann dort
                          // nichts hinzufügen, aber was selber reinschreiben
                          // geht".
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const Key('task_step_add'),
                              onPressed: _stepController.text.trim().isEmpty
                                  ? null
                                  : _addStep,
                              icon: const Icon(Icons.add, size: 20),
                              label: const Text('Schritt hinzufügen'),
                            ),
                          ),
                          // Der Moment der KI-Hilfe: aus dem Titel werden
                          // Mikroschritte, die als Vorschlag in der Liste
                          // landen. Ohne KI fehlt genau dieser Block, sonst
                          // nichts.
                          AiSuggestionBox(
                            task: AiTask.splitTask,
                            inputBuilder: () {
                              final title = _titleController.text.trim();
                              return title.isEmpty ? null : title;
                            },
                            onAccept: (suggestion) =>
                                _acceptSuggestions([suggestion]),
                            onAcceptAll: _acceptSuggestions,
                          ),
                          const SizedBox(height: 8),
                          // Was die App gefunden hat, steht über der eigenen
                          // Liste – antippen genügt, getippt werden muss
                          // nichts.
                          if (_mode == RecallMode.helping) ...[
                            RecallPanel(
                              prefix: 'task',
                              state: _check,
                              hits: _found,
                              nudges: RecallNudges.task,
                              onPick: _takeFromHistory,
                              onResume: _resumeFromHistory,
                              resumeLabel: 'Daran weitermachen',
                            ),
                            const SizedBox(height: 16),
                          ],
                          for (var index = 0; index < _steps.length; index++)
                            ListTile(
                              key: Key('task_step_$index'),
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                Icons.circle_outlined,
                                size: 18,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              title: Text(_steps[index]),
                              trailing: IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setState(() => _steps.removeAt(index)),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    BigActionButton(
                      key: const Key('task_start'),
                      label: 'Los geht’s',
                      onPressed: _canStart && !_saving ? _start : null,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
