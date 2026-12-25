import 'dart:typed_data';
import 'dart:ui';

import 'package:neurohelp/core/files/file_saver.dart';

/// Merkt sich, was weitergegeben werden sollte, statt ein System-Blatt zu
/// öffnen.
class RecordingFileSaver implements FileSaver {
  final List<({String fileName, String content})> saved = [];

  @override
  Future<void> save({
    required String fileName,
    required String content,
    String mimeType = 'text/plain',
    String? subject,
    Rect? origin,
  }) async => saved.add((fileName: fileName, content: content));

  @override
  Future<void> saveBytes({
    required String fileName,
    required Uint8List bytes,
    String mimeType = 'application/octet-stream',
    String? subject,
    Rect? origin,
  }) async {}

  @override
  Future<void> clearLeftovers({
    Duration olderThan = ShareFileSaver.gracePeriod,
  }) async {}
}
