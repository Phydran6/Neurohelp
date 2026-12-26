/// Eine veröffentlichte Version.
class AppRelease {
  const AppRelease({
    required this.version,
    required this.pageUrl,
    this.notes = '',
    this.published,
    this.sizeBytes,
  });

  final String version;

  /// Die Seite dazu: das Release auf GitHub oder der App Store.
  final String pageUrl;

  /// Release-Notizen, schon lesbar gemacht ([readableNotes]).
  final String notes;
  final DateTime? published;

  /// Größe der Datei, die dieses Gerät lädt.
  final int? sizeBytes;
}

/// Woher diese Installation ihre Updates bekommt.
enum UpdateSource { github, playStore, appStore }

/// Alles, was die Seite „App-Update" über den Stand wissen muss.
class UpdateInfo {
  const UpdateInfo({
    required this.source,
    required this.installed,
    this.latest,
    this.isNewer = false,
    this.lastCheck,
    this.canSelfInstall = false,
    this.installAllowed = false,
    this.notificationsAllowed = true,
  });

  final UpdateSource source;

  /// Die installierte Version, z. B. `0.8.1 (77)`.
  final String installed;

  /// Die zuletzt gesehene Version. `null`, solange nie geprüft wurde.
  final AppRelease? latest;

  /// Ob [latest] neuer ist als das Installierte.
  final bool isNewer;
  final DateTime? lastCheck;

  /// Nur die Android-APK von GitHub kann sich selbst aktualisieren.
  final bool canSelfInstall;

  /// Ob „Unbekannte Apps installieren" für Neurohelp erlaubt ist.
  final bool installAllowed;

  /// Ohne diese Erlaubnis kann bei geschlossener App nichts erinnern.
  final bool notificationsAllowed;
}

/// Eine Prüfung oder ein Start, der nicht ging. [message] ist für den User.
class UpdateException implements Exception {
  const UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Vergleicht zwei Versionsnummern nach Semantic Versioning.
///
/// `true`, wenn [candidate] neuer ist als [current]. Unlesbares gilt nie als
/// neuer – lieber ein Update verpassen als eins anbieten, das keins ist.
bool isNewerVersion(String candidate, String current) {
  List<int>? parse(String text) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(text.trim());
    if (match == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
  }

  final a = parse(candidate);
  final b = parse(current);
  if (a == null) return false;
  if (b == null) return true;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  // Gleiche Nummer: die fertige Fassung ist neuer als die Vorabversion.
  return !candidate.contains('-') && current.contains('-');
}

/// Macht Release-Notizen lesbar: Markdown-Zeichen raus, und die festen
/// Zeilenumbrüche aus dem Changelog wieder zu ganzen Absätzen.
String readableNotes(String markdown) {
  const headings = {
    'Added': 'Neu',
    'Changed': 'Geändert',
    'Fixed': 'Behoben',
    'Removed': 'Entfernt',
    'Security': 'Sicherheit',
  };
  final blocks = <String>[];
  // Ob die nächste Zeile den letzten Block fortsetzt.
  var open = false;

  for (final raw in markdown.split('\n')) {
    final line = raw
        .replaceAll('**', '')
        .replaceAll('`', '')
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (match) => match.group(1)!,
        )
        .trim();
    if (line.isEmpty) {
      open = false;
      continue;
    }
    final heading = RegExp(r'^#+\s*(.+)$').firstMatch(line)?.group(1);
    final bullet = RegExp(r'^[*-]\s+(.+)$').firstMatch(line)?.group(1);
    if (heading != null) {
      blocks.add(headings[heading] ?? heading);
      open = false;
    } else if (bullet != null) {
      blocks.add('• $bullet');
      open = true;
    } else if (open) {
      blocks.last = '${blocks.last} $line';
    } else {
      blocks.add(line);
      open = true;
    }
  }
  return blocks.join('\n\n');
}
