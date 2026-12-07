// Automatisches Release: Version bestimmen und Dateien nachziehen.
//
// Läuft in `.github/workflows/auto-release.yml`, nachdem ein Merge nach
// `main` durchs CI gekommen ist. Lokal geht es genauso:
//
//   dart run tool/release.dart plan            # zeigt die nächste Version
//   dart run tool/release.dart plan --bump=minor
//   dart run tool/release.dart apply 0.3.0     # schreibt pubspec, Changelog …
//
// `plan` schreibt `version=…`, `previous=…` und `bump=…` auf stdout, eine
// Zeile je Wert – so lassen sie sich direkt an `$GITHUB_OUTPUT` hängen. Bei
// `bump=none` ist `version` leer: Dann gibt es nichts zu veröffentlichen.
//
// Die Regeln stehen in docs/RELEASE.md, Abschnitt „Automatisches Release".

import 'dart:io';

import 'release/release_plan.dart';

const _repoUrl = 'https://github.com/Phydran6/Neurohelp';

Future<void> main(List<String> args) async {
  if (args.isEmpty) _usage();

  switch (args.first) {
    case 'plan':
      final forced = args
          .where((a) => a.startsWith('--bump='))
          .map((a) => a.substring('--bump='.length))
          .firstOrNull;
      await _plan(forced: forced);
    case 'apply':
      if (args.length < 2) _usage();
      await _apply(args[1]);
    case 'notes':
      if (args.length < 3) _usage();
      _notes(args[1], int.parse(args[2]));
    default:
      _usage();
  }
}

Never _usage() {
  stderr.writeln(
    'Aufruf: dart run tool/release.dart plan [--bump=patch|minor|major]\n'
    '        dart run tool/release.dart apply <version>\n'
    '        dart run tool/release.dart notes <version> <max-zeichen>',
  );
  exit(64);
}

Future<void> _plan({String? forced}) async {
  final current = _pubspecVersion();
  final tags = await _tags();
  final latestTag = tags.isEmpty ? null : (tags.toList()..sort()).last;

  // Steht in der pubspec schon eine Version, die es als Tag noch nicht gibt,
  // hat ein Mensch sie bewusst gesetzt – dann wird genau die veröffentlicht.
  final untaggedManual =
      !tags.contains(current) &&
      (latestTag == null || current.compareTo(latestTag) > 0);

  final base = tags.contains(current) ? current : latestTag;
  final commits = await _commitsSince(base == null ? null : 'v$base');

  final bump = forced != null ? Bump.values.byName(forced) : bumpFor(commits);

  String next;
  if (bump == Bump.none) {
    next = '';
  } else if (untaggedManual) {
    next = current.toString();
  } else {
    next = (base ?? current).bump(bump).toString();
  }

  stdout
    ..writeln('version=$next')
    ..writeln('previous=${base ?? ''}')
    ..writeln('bump=${bump.name}')
    ..writeln('commits=${commits.length}');
}

Future<void> _apply(String version) async {
  final next = SemVer.tryParse(version);
  if (next == null) {
    stderr.writeln('"$version" ist keine gültige Version.');
    exit(65);
  }

  final previous = _pubspecVersion();
  final tags = await _tags();
  final base = tags.contains(previous)
      ? previous
      : (tags.isEmpty ? null : (tags.toList()..sort()).last);
  final commits = await _commitsSince(base == null ? null : 'v$base');
  final date = DateTime.now().toUtc().toIso8601String().substring(0, 10);

  _rewrite('pubspec.yaml', (s) => setPubspecVersion(s, '$next'));
  _rewrite(
    'lib/core/config/app_version.dart',
    (s) => setAppVersionFallback(s, '$next'),
  );
  _rewrite(
    'CHANGELOG.md',
    (s) => promoteUnreleased(
      s,
      version: '$next',
      previous: '${base ?? previous}',
      date: date,
      commits: commits,
      repoUrl: _repoUrl,
    ),
  );
  _rewrite(
    'README.md',
    (s) => updateReadmeLinks(s, from: '${base ?? previous}', to: '$next'),
  );

  // Die Texte „Was ist neu" für beide Stores.
  final section = sectionFor(File('CHANGELOG.md').readAsStringSync(), '$next');
  File(
    'ios/fastlane/metadata/de-DE/release_notes.txt',
  ).writeAsStringSync('${storeNotes(section, maxLength: 4000)}\n');
  File(
    'android/fastlane/metadata/android/de-DE/changelogs/default.txt',
  ).writeAsStringSync('${storeNotes(section, maxLength: 500)}\n');

  stdout.writeln('Version $previous -> $next');
}

void _notes(String version, int maxLength) {
  final section = sectionFor(File('CHANGELOG.md').readAsStringSync(), version);
  stdout.writeln(storeNotes(section, maxLength: maxLength));
}

SemVer _pubspecVersion() {
  final line = File(
    'pubspec.yaml',
  ).readAsLinesSync().firstWhere((l) => l.startsWith('version:'));
  final version = SemVer.tryParse(line.substring('version:'.length).trim());
  if (version == null) {
    stderr.writeln('Version in pubspec.yaml nicht lesbar: $line');
    exit(65);
  }
  return version;
}

Future<Set<SemVer>> _tags() async {
  final out = await _git(['tag', '--list', 'v*']);
  return out.split('\n').map(SemVer.tryParse).whereType<SemVer>().toSet();
}

Future<List<ReleaseCommit>> _commitsSince(String? tag) async {
  // %x1f trennt Betreff und Text, %x1e die Commits. Merge-Commits zählen
  // nicht: „Merge pull request #12" sagt nichts über die Art der Änderung,
  // die Commits darin schon.
  final out = await _git([
    'log',
    '--no-merges',
    '--format=%s%x1f%b%x1e',
    if (tag != null) '$tag..HEAD' else 'HEAD',
  ]);
  return out
      .split('\x1e')
      .map((c) => c.trim())
      .where((c) => c.isNotEmpty)
      .map((c) {
        final parts = c.split('\x1f');
        return ReleaseCommit(
          parts.first.trim(),
          parts.length > 1 ? parts[1] : '',
        );
      })
      // Der Release-Commit selbst zählt nie – sonst zöge jedes Release
      // sofort das nächste nach sich.
      .where((c) => !c.subject.startsWith('chore(release)'))
      .toList();
}

Future<String> _git(List<String> args) async {
  final result = await Process.run('git', args);
  if (result.exitCode != 0) {
    stderr.writeln('git ${args.join(' ')} schlug fehl:\n${result.stderr}');
    exit(70);
  }
  return result.stdout as String;
}

void _rewrite(String path, String Function(String) change) {
  final file = File(path);
  file.writeAsStringSync(change(file.readAsStringSync()));
}
