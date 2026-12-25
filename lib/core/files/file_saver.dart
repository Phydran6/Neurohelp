import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../logging/app_logger.dart';

/// Gibt eine Datei aus der App heraus.
///
/// Bewusst über das System-Blatt statt in einen festen Ordner: Auf Android
/// liegt der Ordner der App app-privat, dort findet der User die Datei nie
/// wieder. Über das Blatt entscheidet er selbst – Dateien-App,
/// Passwort-Manager, Kalender, Cloud, an sich selbst schicken.
///
/// Damit ist auch die Frage „Sicherung in die Cloud?" beantwortet, ohne dass
/// die App einen einzigen Cloud-Dienst kennen muss: Im Blatt stehen iCloud
/// Drive, Google Drive, Dropbox und alles andere, was auf dem Gerät
/// installiert ist. Der User wählt.
abstract interface class FileSaver {
  /// Bietet [content] unter [fileName] zum Speichern an.
  ///
  /// [origin] ist der Bereich, aus dem das Blatt aufklappt – auf dem iPad ein
  /// Pflichtwert, sonst erscheint es in der Ecke.
  Future<void> save({
    required String fileName,
    required String content,
    String mimeType = 'text/plain',
    String? subject,
    Rect? origin,
  });

  /// Dasselbe für Binärdaten – die gepackte Sicherungsdatei.
  Future<void> saveBytes({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? subject,
    Rect? origin,
  });

  /// Räumt Zwischendateien früherer Weitergaben weg, die älter als [olderThan]
  /// sind. Mit [Duration.zero] alle.
  Future<void> clearLeftovers({
    Duration olderThan = ShareFileSaver.gracePeriod,
  });
}

/// Schreibt die Datei in den temporären Ordner und reicht sie weiter.
///
/// Weggeräumt wird sie nicht sofort, sondern beim nächsten Mal: Die
/// empfangende App liest oft erst, wenn das Blatt längst zu ist. Liegen
/// bleiben darf sie aber auch nicht – darin stehen die ganze Historie oder
/// die Wiederherstellungs-Codes, unverschlüsselt.
class ShareFileSaver implements FileSaver {
  const ShareFileSaver();

  /// So lange hat die empfangende App Zeit, die Datei abzuholen.
  static const Duration gracePeriod = Duration(hours: 1);

  /// Eigener Unterordner, damit beim Aufräumen nichts Fremdes erwischt wird.
  static const String folderName = 'weitergabe';

  /// Dorthin legt `share_plus` auf Android seine eigene Kopie.
  static const String _pluginFolder = 'share_plus';

  @override
  Future<void> clearLeftovers({Duration olderThan = gracePeriod}) async {
    try {
      final temporary = await getTemporaryDirectory();
      final limit = DateTime.now().subtract(olderThan);

      for (final name in const [folderName, _pluginFolder]) {
        final folder = Directory(p.join(temporary.path, name));
        if (!folder.existsSync()) continue;
        await for (final entry in folder.list(recursive: true)) {
          await _deleteIfOld(entry, limit);
        }
      }

      // Bis Version 0.3.4 lagen die Dateien direkt im temporären Ordner.
      await for (final entry in temporary.list()) {
        if (p.basename(entry.path).startsWith('neurohelp-')) {
          await _deleteIfOld(entry, limit);
        }
      }
    } on Exception catch (error, stackTrace) {
      // Aufräumen ist Beiwerk und darf nie etwas anderes aufhalten.
      AppLogger.error(
        'Zwischendateien nicht weggeräumt',
        scope: 'files',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  static Future<void> _deleteIfOld(
    FileSystemEntity entry,
    DateTime limit,
  ) async {
    if (entry is! File) return;
    final modified = (await entry.stat()).modified;
    if (modified.isAfter(limit)) return;
    await entry.delete();
  }

  @override
  Future<void> save({
    required String fileName,
    required String content,
    String mimeType = 'text/plain',
    String? subject,
    Rect? origin,
  }) async {
    final file = await _write(
      fileName,
      (file) => file.writeAsString(content, flush: true),
    );
    await _share(file, fileName, mimeType, subject, origin);
  }

  @override
  Future<void> saveBytes({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? subject,
    Rect? origin,
  }) async {
    final file = await _write(
      fileName,
      (file) => file.writeAsBytes(bytes, flush: true),
    );
    await _share(file, fileName, mimeType, subject, origin);
  }

  Future<File> _write(
    String fileName,
    Future<File> Function(File file) writer,
  ) async {
    await clearLeftovers();
    final temporary = await getTemporaryDirectory();
    final directory = Directory(p.join(temporary.path, folderName));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, fileName));
    return writer(file);
  }

  static Future<void> _share(
    File file,
    String fileName,
    String mimeType,
    String? subject,
    Rect? origin,
  ) async {
    // share_plus 13: ein Parameterobjekt statt vieler Argumente.
    // `Share.shareXFiles` gibt es noch, ist aber abgekündigt.
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType, name: fileName)],
        subject: subject,
        sharePositionOrigin: origin,
      ),
    );
  }
}

/// Tut nichts – für Tests und für Plattformen ohne System-Blatt.
class NoFileSaver implements FileSaver {
  const NoFileSaver();

  @override
  Future<void> clearLeftovers({
    Duration olderThan = ShareFileSaver.gracePeriod,
  }) async {}

  @override
  Future<void> save({
    required String fileName,
    required String content,
    String mimeType = 'text/plain',
    String? subject,
    Rect? origin,
  }) async {}

  @override
  Future<void> saveBytes({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? subject,
    Rect? origin,
  }) async {}
}
