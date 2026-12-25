import 'dart:convert';

import 'calendar_service.dart';

/// Erzeugt ICS-Dateien (RFC 5545).
///
/// Der Weg für alle, die keinen Kalenderzugriff geben wollen oder deren
/// Kalender die App nicht kennt. Ohne Kollisionsprüfung – die Datei weiß
/// nichts von anderen Terminen (Konzept, Abschnitt 8, Schritt 7).
abstract final class IcsExporter {
  /// Baut den Inhalt einer `.ics`-Datei für [event].
  ///
  /// [uid] und [stamp] sind überschreibbar, damit die Ausgabe testbar ist.
  static String export(CalendarEvent event, {String? uid, DateTime? stamp}) {
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//Neurohelp//DE',
      'CALSCALE:GREGORIAN',
      'BEGIN:VEVENT',
      'UID:${uid ?? _uidFor(event)}',
      'DTSTAMP:${_utc(stamp ?? DateTime.now())}',
      'DTSTART:${_utc(event.start)}',
      'DTEND:${_utc(event.end)}',
      'SUMMARY:${_escape(event.title)}',
      if (event.location != null) 'LOCATION:${_escape(event.location!)}',
      if (event.description != null)
        'DESCRIPTION:${_escape(event.description!)}',
      'END:VEVENT',
      'END:VCALENDAR',
    ];

    // RFC 5545 verlangt CRLF als Zeilenende.
    return lines.map(_fold).join('\r\n');
  }

  static String _uidFor(CalendarEvent event) =>
      '${event.start.microsecondsSinceEpoch}@neurohelp';

  /// Zeitstempel in UTC, im Basisformat ohne Trenner.
  static String _utc(DateTime value) {
    final utc = value.toUtc();
    String two(int n) => n.toString().padLeft(2, '0');

    return '${utc.year.toString().padLeft(4, '0')}'
        '${two(utc.month)}${two(utc.day)}'
        'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  }

  /// Sonderzeichen maskieren, sonst zerreißt ein Komma die Datei.
  static String _escape(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll(';', '\\;')
      .replaceAll(',', '\\,')
      // Auch ein einzelnes CR: Es würde sonst als Zeilenende gelesen, und
      // der Rest des Titels stünde als eigenes Feld in der Datei.
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .replaceAll('\n', '\\n');

  /// Zeilen über 75 Oktetts werden umgebrochen, Fortsetzung mit Leerzeichen.
  ///
  /// Gezählt werden Oktetts, umgebrochen wird nur zwischen ganzen Zeichen –
  /// sonst zerfällt ein Umlaut oder ein Emoji am Zeilenende in zwei Hälften.
  static String _fold(String line) {
    final buffer = StringBuffer();
    var used = 0;

    for (final rune in line.runes) {
      final char = String.fromCharCode(rune);
      final size = utf8.encode(char).length;
      if (used + size > 75) {
        buffer.write('\r\n ');
        used = 1;
      }
      buffer.write(char);
      used += size;
    }
    return buffer.toString();
  }
}
