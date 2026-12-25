/// Nimmt aus Fehlertexten heraus, was nicht ins Fehlerprotokoll gehört.
///
/// Fehlertexte schreiben andere: Scheitert ein Datenbankzugriff, hängt
/// sqflite die gespeicherten Werte an – also den Aufgabentext. Ein kaputtes
/// JSON zitiert sich selbst, eine Adresse kann ein Einmal-Token tragen. Die
/// App verspricht „keine Inhalte", und das muss auch für diese Texte gelten.
///
/// Im Zweifel lieber zu viel weg: Was passiert ist und wo, steht im vorderen
/// Teil der Meldung und im Stack.
String redactForLog(String text) {
  var result = text;

  // Ab hier folgen nur noch Werte. Sie können alles enthalten, auch
  // Zeilenumbrüche und Klammern – deshalb bis zum Ende.
  for (final marker in _valuesFollow) {
    final match = marker.firstMatch(result);
    if (match != null) result = '${result.substring(0, match.end)} $_removed';
  }

  for (final (pattern, replacement) in _replacements) {
    result = result.replaceAllMapped(pattern, replacement);
  }
  return result;
}

const _removed = '[entfernt]';

final _valuesFollow = [
  // sqflite: DatabaseException(…) sql '…' args [Mama anrufen, …]
  RegExp(r"' args(?= )"),
  // sqlite3: Causing statement: …, parameters: Mama anrufen, …
  RegExp(', parameters:'),
  // FormatException zitiert danach die Stelle im Text.
  RegExp(r'\(at (?:line \d+, )?character \d+\)'),
];

final List<(RegExp, String Function(Match))> _replacements = [
  // Nummer, Empfänger und Text stehen direkt in der Adresse.
  (
    RegExp(r'\b(tel|sms|smsto|mailto|whatsapp):\S+', caseSensitive: false),
    (match) => '${match[1]}:$_removed',
  ),
  // Alles hinter ? oder # kann ein Token sein, der Rest hilft beim Suchen.
  (
    RegExp(r'\b([a-z][a-z0-9+.-]*://[^\s?#]*)[?#]\S*', caseSensitive: false),
    (match) => '${match[1]}?$_removed',
  ),
  (
    RegExp(r'\b(bearer)\s+[^\s,;"]+', caseSensitive: false),
    (match) => '${match[1]} $_removed',
  ),
  (RegExp(r'\bsk-[A-Za-z0-9_-]{6,}'), (match) => _removed),
  // Anmelde-Token von Supabase (JWT).
  (RegExp(r'\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_.-]+'), (match) => _removed),
  (RegExp(r'[^\s<>"(),;:]+@[^\s<>"(),;:]+\.[A-Za-z]{2,}'), (match) => _removed),
];
