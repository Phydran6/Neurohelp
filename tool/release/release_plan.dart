/// Die reine Logik hinter dem automatischen Release – ohne Git, ohne Dateien.
///
/// Getrennt von `tool/release.dart`, damit sie sich in `flutter test`
/// prüfen lässt. Eine falsch hochgezählte Version landet sonst im Store und
/// lässt sich dort nicht mehr zurücknehmen.
library;

/// Wie weit die Version springt.
enum Bump { none, patch, minor, major }

const _toolingScopes = {'ci', 'docs', 'test', 'tests', 'release'};

/// Ein Commit, so weit er für die Version zählt.
class ReleaseCommit {
  const ReleaseCommit(this.subject, [this.body = '']);

  final String subject;
  final String body;

  static final _header = RegExp(r'^(\w+)(\(([^)]*)\))?(!)?:\s*(.+)$');

  /// Typ nach Conventional Commits, kleingeschrieben – oder `null`.
  String? get type => _header.firstMatch(subject)?.group(1)?.toLowerCase();

  String? get scope => _header.firstMatch(subject)?.group(3)?.toLowerCase();

  /// Die Beschreibung ohne `feat(x):` davor.
  String get description =>
      _header.firstMatch(subject)?.group(5)?.trim() ?? subject.trim();

  bool get isBreaking =>
      _header.firstMatch(subject)?.group(4) == '!' ||
      RegExp(r'^BREAKING[ -]CHANGE:', multiLine: true).hasMatch(body);

  /// Was dieser eine Commit für die Version bedeutet.
  ///
  /// `docs`, `test`, `ci`, `style` und andere `chore`s ändern an der
  /// ausgelieferten App nichts – dafür gibt es kein neues Release. Ein
  /// Paket-Update (`chore(deps)`, `build(deps)`) dagegen landet in der App
  /// und zählt als Fehlerbehebung.
  Bump get bump {
    if (isBreaking) return Bump.major;
    // Ein Fehler in der Pipeline oder in der Doku ist kein App-Fehler:
    // `fix(ci): …` braucht keine neue Version im Store.
    if (_toolingScopes.contains(scope)) return Bump.none;
    switch (type) {
      case 'feat':
        return Bump.minor;
      case 'fix':
      case 'perf':
      case 'refactor':
      case 'revert':
      case 'security':
        return Bump.patch;
      case 'chore':
      case 'build':
        return scope == 'deps' ? Bump.patch : Bump.none;
      default:
        return Bump.none;
    }
  }
}

/// Der größte Sprung aller Commits.
Bump bumpFor(Iterable<ReleaseCommit> commits) {
  var result = Bump.none;
  for (final commit in commits) {
    if (commit.bump.index > result.index) result = commit.bump;
  }
  return result;
}

/// Eine Version nach Semantic Versioning, ohne Build-Nummer.
class SemVer implements Comparable<SemVer> {
  const SemVer(this.major, this.minor, this.patch, [this.pre = '']);

  static final _pattern = RegExp(
    r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+.*)?$',
  );

  /// Liest `1.2.3`, `v1.2.3`, `1.2.3-alpha.4` und `1.2.3+17`.
  static SemVer? tryParse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    return SemVer(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      match.group(4) ?? '',
    );
  }

  final int major;
  final int minor;
  final int patch;

  /// Vorabzusatz ohne Bindestrich, z.B. `alpha.4`. Leer bei einer
  /// normalen Version.
  final String pre;

  bool get isPrerelease => pre.isNotEmpty;

  /// Die nächste Version.
  ///
  /// Vor 1.0 ist ein Bruch nach Semantic Versioning erlaubt, ohne dass die
  /// erste Stelle springt. Ein `feat!` macht dann aus 0.3.1 eine 0.4.0, nicht
  /// eine 1.0.0 – den Sprung auf 1.0 entscheidet ein Mensch.
  ///
  /// Aus einer Vorabversion wird ihre fertige Fassung: 0.3.0-alpha.2 → 0.3.0.
  SemVer bump(Bump kind) {
    if (kind == Bump.none) return this;
    if (isPrerelease) return SemVer(major, minor, patch);

    switch (kind) {
      case Bump.major:
        return major == 0 ? SemVer(0, minor + 1, 0) : SemVer(major + 1, 0, 0);
      case Bump.minor:
        return SemVer(major, minor + 1, 0);
      case Bump.patch:
        return SemVer(major, minor, patch + 1);
      case Bump.none:
        return this;
    }
  }

  @override
  int compareTo(SemVer other) {
    for (final pair in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
    ]) {
      if (pair.$1 != pair.$2) return pair.$1.compareTo(pair.$2);
    }
    // Eine Vorabversion liegt vor ihrer fertigen Fassung.
    if (pre == other.pre) return 0;
    if (pre.isEmpty) return 1;
    if (other.pre.isEmpty) return -1;
    return pre.compareTo(other.pre);
  }

  @override
  bool operator ==(Object other) => other is SemVer && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, pre);

  @override
  String toString() =>
      pre.isEmpty ? '$major.$minor.$patch' : '$major.$minor.$patch-$pre';
}

/// Setzt `version:` in der pubspec.yaml. Die Build-Nummer bleibt stehen –
/// die setzt ohnehin die CI.
String setPubspecVersion(String pubspec, String version) {
  final pattern = RegExp(r'^version:\s*([^\s+#]+)(\+\d+)?', multiLine: true);
  if (!pattern.hasMatch(pubspec)) {
    throw const FormatException('pubspec.yaml enthält keine Zeile "version:".');
  }
  return pubspec.replaceFirstMapped(
    pattern,
    (m) => 'version: $version${m.group(2) ?? '+1'}',
  );
}

/// Setzt `fallbackName` in `lib/core/config/app_version.dart`.
String setAppVersionFallback(String source, String version) {
  final pattern = RegExp(r"(static const String fallbackName = ')[^']*(';)");
  if (!pattern.hasMatch(source)) {
    throw const FormatException('fallbackName nicht gefunden.');
  }
  return source.replaceFirstMapped(
    pattern,
    (m) => '${m.group(1)}$version${m.group(2)}',
  );
}

/// Macht aus `[Unreleased]` den Abschnitt der neuen Version.
///
/// Steht unter `[Unreleased]` nichts – jemand hat den Changelog vergessen –,
/// entsteht der Abschnitt aus den Commit-Betreffs. Besser eine knappe Notiz
/// als ein Release, zu dem gar nichts dasteht.
String promoteUnreleased(
  String changelog, {
  required String version,
  required String previous,
  required String date,
  required List<ReleaseCommit> commits,
  required String repoUrl,
}) {
  final heading = RegExp(r'^## \[Unreleased\][^\n]*\n', multiLine: true);
  final match = heading.firstMatch(changelog);
  if (match == null) {
    throw const FormatException(
      'CHANGELOG.md hat keinen [Unreleased]-Abschnitt.',
    );
  }

  final rest = changelog.substring(match.end);
  final next = RegExp(r'^## ', multiLine: true).firstMatch(rest);
  final body = (next == null ? rest : rest.substring(0, next.start)).trim();
  final after = next == null ? '' : rest.substring(next.start);

  final section = body.isNotEmpty ? body : _notesFromCommits(commits);

  var result =
      '${changelog.substring(0, match.start)}'
      '## [Unreleased]\n\n'
      '## [$version] - $date\n\n'
      '$section\n\n'
      '$after';

  // Vergleichs-Links unten nachziehen.
  final unreleasedLink = RegExp(r'^\[Unreleased\]:.*$', multiLine: true);
  final newLinks =
      '[Unreleased]: $repoUrl/compare/v$version...HEAD\n'
      '[$version]: $repoUrl/releases/tag/v$version';
  if (unreleasedLink.hasMatch(result)) {
    result = result.replaceFirst(unreleasedLink, newLinks);
  } else {
    result = '${result.trimRight()}\n\n$newLinks\n';
  }

  // `previous` wird nur für die Lesbarkeit im Aufruf gebraucht – der Link
  // auf die Vorversion steht schon im Changelog.
  assert(previous.isNotEmpty);
  return result;
}

String _notesFromCommits(List<ReleaseCommit> commits) {
  final added = <String>[];
  final fixed = <String>[];
  final changed = <String>[];

  for (final commit in commits) {
    if (commit.bump == Bump.none) continue;
    final line = '- ${_capitalize(commit.description)}';
    switch (commit.type) {
      case 'feat':
        added.add(line);
      case 'fix':
      case 'security':
        fixed.add(line);
      default:
        changed.add(line);
    }
  }

  final parts = <String>[
    if (added.isNotEmpty) '### Added\n\n${added.join('\n')}',
    if (changed.isNotEmpty) '### Changed\n\n${changed.join('\n')}',
    if (fixed.isNotEmpty) '### Fixed\n\n${fixed.join('\n')}',
  ];
  return parts.isEmpty
      ? '### Changed\n\n- Kleinere Verbesserungen'
      : parts.join('\n\n');
}

String _capitalize(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

/// Zieht die Download-Links in der README auf die neue Version.
String updateReadmeLinks(
  String readme, {
  required String from,
  required String to,
}) {
  return readme
      .replaceAll(
        RegExp(
          'releases/download/v${RegExp.escape(from)}/Neurohelp-${RegExp.escape(from)}',
        ),
        'releases/download/v$to/Neurohelp-$to',
      )
      // Das Versions-Abzeichen oben im README. Shields.io trennt Felder mit
      // Bindestrichen, ein Bindestrich in der Version steht dort doppelt.
      .replaceAll(
        'badge/Version-${from.replaceAll('-', '--')}-',
        'badge/Version-${to.replaceAll('-', '--')}-',
      );
}

/// Macht aus einem Changelog-Abschnitt Klartext für die Stores.
///
/// App Store und Play zeigen kein Markdown. Überschriften wie „### Fixed"
/// fallen weg, Fettschrift verliert ihre Sternchen, und der Text wird auf
/// [maxLength] gekürzt – Apple erlaubt 4000 Zeichen, Google 500.
String storeNotes(String markdown, {required int maxLength}) {
  // Absätze statt Zeilen: Im Changelog ist der Text bei 80 Zeichen
  // umbrochen, im Store sähe das wie mitten im Satz abgerissen aus.
  // Fortsetzungszeilen werden deshalb an ihren Punkt angehängt.
  final blocks = <String>[];
  var open = false;
  for (final raw in markdown.split('\n')) {
    final line = raw.trim();
    if (line.startsWith('#') || line.isEmpty) {
      open = false;
      continue;
    }
    final clean = line
        .replaceAll('**', '')
        .replaceAll('`', '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m.group(1)!);
    if (clean.startsWith('- ')) {
      blocks.add('• ${clean.substring(2)}');
      open = true;
    } else if (open && blocks.isNotEmpty) {
      blocks[blocks.length - 1] = '${blocks.last} $clean';
    } else {
      blocks.add(clean);
      open = true;
    }
  }

  var text = blocks.join('\n').trim();
  if (text.isEmpty) text = 'Kleinere Verbesserungen.';
  if (text.length <= maxLength) return text;

  const ellipsis = ' …';
  final cut = text.substring(0, maxLength - ellipsis.length);
  final lastBreak = cut.lastIndexOf('\n');
  return '${(lastBreak > maxLength ~/ 2 ? cut.substring(0, lastBreak) : cut).trimRight()}$ellipsis';
}

/// Schneidet den Abschnitt einer Version aus dem Changelog.
String sectionFor(String changelog, String version) {
  final heading = RegExp(
    '^## \\[${RegExp.escape(version)}\\][^\\n]*\\n',
    multiLine: true,
  );
  final match = heading.firstMatch(changelog);
  if (match == null) return '';
  final rest = changelog.substring(match.end);
  final next = RegExp(r'^## |^\[[^\]]+\]: ', multiLine: true).firstMatch(rest);
  return (next == null ? rest : rest.substring(0, next.start)).trim();
}
