import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'backup_document.dart';

/// Zwischen [BackupDocument] und den Bytes einer Datei.
///
/// **Warum gzip und nicht zip:** Eine Sicherung ist genau eine Datei, kein
/// Ordner. Ein Zip-Archiv bräuchte dafür ein zusätzliches Paket und würde ein
/// Verzeichnis nachbilden, in dem eine einzige Datei liegt. Gzip steckt in
/// Dart schon drin und packt dieselben Daten auf etwa ein Zehntel.
///
/// **Warum trotzdem lesbar:** Wer die Datei entpackt, findet reines JSON –
/// nachvollziehbar, durchsuchbar, im Notfall von Hand reparierbar. Und beim
/// Einlesen wird auch ungepacktes JSON angenommen: Manche Cloud-Dienste und
/// Mail-Programme packen Anhänge unterwegs selbst aus.
abstract final class BackupCodec {
  /// Endung der Sicherungsdatei.
  ///
  /// Bewusst eine eigene: `.json.gz` würde jedes Archivprogramm anfassen
  /// wollen, `.zip` verspricht einen Ordner. So ist am Namen erkennbar, wozu
  /// die Datei gehört.
  static const String fileExtension = 'nhbackup';

  /// Was der Dateiauswahl-Dialog anbietet.
  ///
  /// Nicht nur die eigene Endung: Mail- und Cloud-Programme benennen Anhänge
  /// gern um, und dann findet der User seine eigene Datei nicht mehr.
  static const List<String> knownExtensions = [fileExtension, 'json', 'gz'];

  static const String mimeType = 'application/gzip';

  /// Die ersten zwei Bytes jeder gzip-Datei.
  static const int _gzipFirst = 0x1f;
  static const int _gzipSecond = 0x8b;

  /// Mehr entpackt die App nicht.
  ///
  /// Eine echte Sicherung ist Text und liegt weit darunter. Ohne Grenze
  /// reicht eine winzige, böse gepackte Datei, um den Speicher des Telefons
  /// zu füllen und die App abzuschießen.
  static const int maxUnpackedBytes = 100 * 1024 * 1024;

  static Uint8List encode(BackupDocument document) {
    final json = jsonEncode(document.toJson());
    return Uint8List.fromList(gzip.encode(utf8.encode(json)));
  }

  /// Liest Bytes zurück in eine Sicherung.
  ///
  /// Nimmt gepacktes und ungepacktes JSON an. Wirft
  /// [BackupFormatException], wenn beides nicht aufgeht.
  static BackupDocument decode(
    List<int> bytes, {
    int maxBytes = maxUnpackedBytes,
  }) {
    if (bytes.isEmpty) {
      throw const BackupFormatException(
        BackupProblem.damaged,
        'Die Datei ist leer.',
      );
    }

    // Ob die Datei gepackt ankam, entscheidet mit, wie ein Lesefehler zu
    // deuten ist: Wer den gzip-Kopf hat, ist eine Sicherung – dann ist ein
    // unlesbarer Inhalt Beschädigung und keine fremde Datei. Das ist kein
    // Haarspalten: „Nimm eine andere Sicherung" und „das ist nicht unsere
    // Datei" schicken den User an völlig verschiedene Orte.
    final packed =
        bytes.length > 1 && bytes[0] == _gzipFirst && bytes[1] == _gzipSecond;

    final text = _text(bytes, packed: packed, maxBytes: maxBytes);

    final Object? raw;
    try {
      raw = jsonDecode(text);
    } on FormatException catch (error) {
      throw BackupFormatException(
        packed ? BackupProblem.damaged : BackupProblem.notABackup,
        packed
            ? 'Die Datei ist unterwegs beschädigt worden. Nimm eine andere '
                  'Sicherung – diese hier lässt sich nicht mehr einspielen.'
            : 'Diese Datei ist keine Sicherung von Neurohelp.',
        technical: error.message,
      );
    }

    return BackupDocument.fromJson(raw);
  }

  static String _text(
    List<int> bytes, {
    required bool packed,
    required int maxBytes,
  }) {
    try {
      return utf8.decode(packed ? _unpack(bytes, maxBytes) : bytes);
    } on FormatException catch (error) {
      throw BackupFormatException(
        BackupProblem.damaged,
        'Die Datei ist unterwegs beschädigt worden.',
        technical: error.message,
      );
    }
  }

  /// Entpackt häppchenweise und hört auf, sobald es zu viel wird.
  static List<int> _unpack(List<int> bytes, int maxBytes) {
    final limited = _LimitedSink(maxBytes);
    final input = gzip.decoder.startChunkedConversion(limited);
    // Kleine Stücke: Ein einziges großes würde der Decoder am Stück
    // entpacken, und die Grenze käme zu spät.
    const step = 16 * 1024;
    for (var start = 0; start < bytes.length; start += step) {
      final end = start + step < bytes.length ? start + step : bytes.length;
      input.add(bytes.sublist(start, end));
    }
    input.close();
    return limited.takeBytes();
  }

  /// Ein Dateiname mit Datum drin, damit mehrere Sicherungen nebeneinander
  /// liegen können, ohne sich gegenseitig zu überschreiben.
  static String fileNameFor(DateTime moment) {
    String two(int value) => value.toString().padLeft(2, '0');
    final stamp =
        '${moment.year}-${two(moment.month)}-${two(moment.day)}'
        '-${two(moment.hour)}${two(moment.minute)}';
    return 'neurohelp-sicherung-$stamp.$fileExtension';
  }
}

/// Sammelt Entpacktes und bricht ab, wenn die Grenze überschritten ist.
class _LimitedSink implements Sink<List<int>> {
  _LimitedSink(this._limit);

  final int _limit;
  final BytesBuilder _bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (_bytes.length + data.length > _limit) {
      throw BackupFormatException(
        BackupProblem.damaged,
        'Diese Datei ist viel zu groß für eine Sicherung von Neurohelp.',
        technical: 'entpackt mehr als $_limit Bytes',
      );
    }
    _bytes.add(data);
  }

  @override
  void close() {}

  List<int> takeBytes() => _bytes.takeBytes();
}
