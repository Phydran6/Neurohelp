import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/logging/app_logger.dart';
import 'package:neurohelp/core/logging/log_redaction.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const secret = 'Befund von Dr. Kern abholen';

  test('ein echter Datenbankfehler verrät keinen Aufgabentext', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(db.close);
    await db.execute('CREATE TABLE tasks (id INTEGER PRIMARY KEY, title TEXT)');
    await db.insert('tasks', {'id': 1, 'title': secret});

    Object? caught;
    try {
      await db.insert('tasks', {'id': 1, 'title': secret});
    } on DatabaseException catch (error) {
      caught = error;
    }

    // Ohne diese Zeile wäre der Test auch dann grün, wenn sqflite die Werte
    // gar nicht mehr mitschickt.
    expect('$caught', contains(secret));

    final entry = AppLogger.formatEntry('Speichern ging nicht', error: caught);
    expect(entry, isNot(contains('Kern')));
    expect(entry, contains('UNIQUE constraint failed'));

    // Auch wenn der Fehler in der Meldung selbst steckt.
    expect(
      AppLogger.formatEntry('Zeile übersprungen: $caught'),
      isNot(contains('Kern')),
    );
  });

  test('das Android-Format von sqflite wird auch über Zeilen gekürzt', () {
    final text = redactForLog(
      "DatabaseException(UNIQUE failed) sql 'INSERT INTO t VALUES (?)' "
      'args [Zeile eins\n$secret]',
    );
    expect(text, startsWith('DatabaseException(UNIQUE failed)'));
    expect(text, isNot(contains('Kern')));
    expect(text, isNot(contains('Zeile eins')));
  });

  test('kaputtes JSON zitiert sich nicht', () {
    Object? caught;
    try {
      int.parse(secret);
    } on FormatException catch (error) {
      caught = error;
    }
    expect('$caught', contains(secret));
    expect(redactForLog('$caught'), isNot(contains('Kern')));
  });

  test('Token, Schlüssel, Nummern und Adressen fallen heraus', () {
    final text = redactForLog(
      'uri=https://x.supabase.co/auth/v1/verify?token=abc123 '
      'neurohelp://login#access_token=geheim '
      'Bearer qwertz sk-ant-api03-abcdef eyJhbGci.eyJzdWIi.sig '
      'tel:+4930123456 mailto:arzt@example.org?body=Hallo jemand@example.org',
    );
    for (final leaked in [
      'abc123',
      'geheim',
      'qwertz',
      'api03',
      'eyJ',
      '4930',
      'arzt',
      'Hallo',
      'jemand@',
    ]) {
      expect(text, isNot(contains(leaked)), reason: leaked);
    }
    expect(text, contains('https://x.supabase.co/auth/v1/verify'));
  });

  test('gewöhnliche Meldungen bleiben, wie sie sind', () {
    const message = 'Datenbank-Migration 3 -> 4, SocketException: errno = 111';
    expect(redactForLog(message), message);
  });
}
