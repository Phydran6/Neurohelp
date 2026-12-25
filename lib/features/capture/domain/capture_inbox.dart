import '../../../core/history/domain/history_event.dart';
import '../../../core/history/domain/history_repository.dart';
import '../../../core/logging/app_logger.dart';
import '../../tasks/domain/task_repository.dart';
import 'capture.dart';

/// Holt gelesene Benachrichtigungen ab und macht Aufgaben daraus.
///
/// Apps im Modus „gleich als Aufgabe" werden beim Abholen sofort zu
/// Aufgaben. Alles andere bleibt als Vorschlag liegen, bis der User es
/// annimmt oder verwirft – auch über einen Neustart hinweg.
class CaptureInbox {
  CaptureInbox(this._bridge, this._tasks, this._history);

  /// Unter diesem Schlüssel steht im Protokoll, aus welcher App die Aufgabe
  /// kam. Liegt schon in gespeicherten Protokollen – nicht umbenennen.
  static const _sourceKey = 'source';
  static const _notificationKey = 'notification';

  final CaptureBridge _bridge;
  final TaskRepository _tasks;
  final HistoryRepository _history;

  /// Holt ab, legt die direkten Aufgaben an und liefert die Vorschläge.
  Future<List<CapturedItem>> sync() async {
    final items = await _bridge.items();
    final suggestions = <CapturedItem>[];
    final done = <String>[];

    for (final item in items) {
      switch (item.mode) {
        case CaptureMode.task:
          try {
            await accept(item, removeFromBridge: false);
            done.add(item.id);
          } on Exception catch (error, stackTrace) {
            AppLogger.error(
              'Aufgabe aus Benachrichtigung ließ sich nicht anlegen',
              scope: 'capture',
              error: error,
              stackTrace: stackTrace,
            );
          }
        case CaptureMode.suggest:
          suggestions.add(item);
        case CaptureMode.off:
          // Inzwischen abgeschaltet: Was davor gelesen wurde, ist nicht mehr
          // gewollt.
          done.add(item.id);
      }
    }

    if (done.isNotEmpty) await _bridge.remove(done);
    // Neueste zuerst – die sind am ehesten noch aktuell.
    suggestions.sort((a, b) => b.postedAt.compareTo(a.postedAt));
    return suggestions;
  }

  /// Macht eine Aufgabe daraus. Liefert die Id des Vorgangs.
  ///
  /// Die Aufgabe hat noch keine Schritte: Beim Öffnen geht es deshalb ans
  /// Zerlegen. Der volle Text der Nachricht steht im Protokoll, damit er
  /// nicht verloren geht, wenn der Titel gekürzt ist.
  Future<String> accept(
    CapturedItem item, {
    bool removeFromBridge = true,
  }) async {
    final entryId = await _tasks.createTask(item.taskTitle());
    final source = item.appLabel ?? 'einer App';
    final full = [
      if ((item.title ?? '').trim().isNotEmpty) item.title!.trim(),
      if ((item.text ?? '').trim().isNotEmpty) item.text!.trim(),
    ].join('\n');
    await _history.logEvent(
      entryId,
      HistoryEventKind.noteAdded,
      note: full.isEmpty ? 'Aus $source.' : 'Aus $source:\n$full',
      data: {_sourceKey: item.packageName, _notificationKey: item.id},
    );
    if (removeFromBridge) await _bridge.remove([item.id]);
    return entryId;
  }

  /// Woher eine Aufgabe kam – für den Weg dorthin zurück.
  ///
  /// `null`, wenn die Aufgabe selbst angelegt wurde oder die App auf diesem
  /// Gerät nicht (mehr) zu öffnen ist. Dann gibt es keinen Knopf.
  Future<CaptureSource?> sourceOf(String entryId) async {
    for (final event in await _history.eventsFor(entryId)) {
      final source = event.data[_sourceKey];
      if (source is! String) continue;
      final app = await _bridge.launchableApp(source);
      if (app == null) return null;
      final id = event.data[_notificationKey];
      return CaptureSource(app: app, notificationId: id is String ? id : null);
    }
    return null;
  }

  Future<bool> openSource(CaptureSource source) => _bridge.openSource(source);

  Future<void> dismiss(CapturedItem item) => _bridge.remove([item.id]);
}
