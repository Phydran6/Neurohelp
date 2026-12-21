import 'dart:convert';

import '../../db/enum_text.dart';

/// Art eines protokollierten Ereignisses.
///
/// „Alles wird geloggt" ist Designprinzip 9 – damit die App sagen kann:
/// *„Du warst hier stehen geblieben."*
enum HistoryEventKind {
  created,
  stepDone,
  stepAdded,
  noteAdded,
  statusChanged,
  handedOver,
  followUpAsked,
  followUpAnswered,
  closed,
}

/// Ein einzelner Eintrag im lückenlosen Protokoll eines Vorgangs.
class HistoryEvent {
  const HistoryEvent({
    required this.id,
    required this.entryId,
    required this.kind,
    required this.createdAt,
    this.note,
    this.data = const {},
  });

  final String id;
  final String entryId;
  final HistoryEventKind kind;
  final DateTime createdAt;

  /// Kurze, für den User lesbare Notiz.
  final String? note;

  /// Feature-spezifische Zusatzdaten.
  final Map<String, Object?> data;

  Map<String, Object?> toRow() {
    return {
      'id': id,
      'entry_id': entryId,
      'kind': kind.name,
      'note': note,
      'data': data.isEmpty ? null : jsonEncode(data),
      'created_at': createdAt.millisecondsSinceEpoch,
    };
  }

  static HistoryEvent fromRow(Map<String, Object?> row) {
    return HistoryEvent(
      id: row['id']! as String,
      entryId: row['entry_id']! as String,
      kind: enumByName(
        HistoryEventKind.values,
        row['kind'],
        fallback: HistoryEventKind.noteAdded,
      ),
      note: row['note'] as String?,
      data: _data(row['data']),
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
    );
  }

  /// Zusatzdaten sind Beiwerk: Sind sie unlesbar, bleibt der Eintrag trotzdem
  /// stehen.
  static Map<String, Object?> _data(Object? raw) {
    if (raw is! String) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, Object?> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}
