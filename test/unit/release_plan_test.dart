import 'package:flutter_test/flutter_test.dart';

import '../../tool/release/release_plan.dart';

void main() {
  group('ReleaseCommit.bump', () {
    Bump of(String subject, [String body = '']) =>
        ReleaseCommit(subject, body).bump;

    test('feat ist ein neues Feature', () {
      expect(of('feat: Overlay beim Anruf'), Bump.minor);
      expect(of('feat(calls): Overlay'), Bump.minor);
    });

    test('fix, perf und Paket-Updates sind Fehlerbehebungen', () {
      expect(of('fix: Leerzeichen in Mails'), Bump.patch);
      expect(of('perf(history): schneller'), Bump.patch);
      expect(of('chore(deps): Bump http'), Bump.patch);
      expect(of('build(deps): Bump gradle'), Bump.patch);
    });

    test('Pipeline, Doku und Tests brauchen kein Release', () {
      expect(of('docs: README'), Bump.none);
      expect(of('ci: schneller'), Bump.none);
      expect(of('fix(ci): Store-Lauf abbrechen'), Bump.none);
      expect(of('chore: aufräumen'), Bump.none);
      expect(of('test: mehr Fälle'), Bump.none);
      expect(of('Merge pull request #12'), Bump.none);
    });

    test('Ausrufezeichen und BREAKING CHANGE sind Brüche', () {
      expect(of('feat!: neues Datenmodell'), Bump.major);
      expect(of('fix(db)!: Spalte weg'), Bump.major);
      expect(of('fix: x', 'Text\n\nBREAKING CHANGE: alles neu'), Bump.major);
    });

    test('der größte Sprung gewinnt', () {
      expect(
        bumpFor(const [
          ReleaseCommit('docs: a'),
          ReleaseCommit('fix: b'),
          ReleaseCommit('feat: c'),
        ]),
        Bump.minor,
      );
      expect(bumpFor(const [ReleaseCommit('docs: a')]), Bump.none);
    });
  });

  group('SemVer', () {
    test('liest die üblichen Schreibweisen', () {
      expect(SemVer.tryParse('0.2.1').toString(), '0.2.1');
      expect(SemVer.tryParse('v1.2.3').toString(), '1.2.3');
      expect(SemVer.tryParse('0.2.1+17').toString(), '0.2.1');
      expect(SemVer.tryParse('0.1.0-alpha.13').toString(), '0.1.0-alpha.13');
      expect(SemVer.tryParse('kaputt'), isNull);
    });

    test('zählt richtig hoch', () {
      final v = SemVer.tryParse('0.2.1')!;
      expect(v.bump(Bump.patch).toString(), '0.2.2');
      expect(v.bump(Bump.minor).toString(), '0.3.0');
      // Vor 1.0 springt ein Bruch nur die mittlere Stelle.
      expect(v.bump(Bump.major).toString(), '0.3.0');
      expect(SemVer.tryParse('1.4.2')!.bump(Bump.major).toString(), '2.0.0');
      expect(v.bump(Bump.none), v);
    });

    test('eine Vorabversion wird zu ihrer fertigen Fassung', () {
      expect(
        SemVer.tryParse('0.3.0-alpha.2')!.bump(Bump.patch).toString(),
        '0.3.0',
      );
    });

    test('ordnet Vorabversionen vor die fertige Fassung', () {
      final list = [
        '0.2.1',
        '0.1.0-alpha.13',
        '0.2.0',
        '0.1.0',
      ].map((s) => SemVer.tryParse(s)!).toList()..sort();
      expect(list.map((v) => '$v'), [
        '0.1.0-alpha.13',
        '0.1.0',
        '0.2.0',
        '0.2.1',
      ]);
    });
  });

  group('Dateien', () {
    test('pubspec behält die Build-Nummer', () {
      expect(
        setPubspecVersion('name: x\nversion: 0.2.1+1\n', '0.3.0'),
        'name: x\nversion: 0.3.0+1\n',
      );
    });

    test('App-Version im Code wird mitgezogen', () {
      const source = "  static const String fallbackName = '0.2.1';";
      expect(
        setAppVersionFallback(source, '0.3.0'),
        "  static const String fallbackName = '0.3.0';",
      );
    });

    const changelog = '''
# Changelog

## [Unreleased]

### Fixed

- **Mails** sehen wieder normal aus

## [0.2.1] - 2026-11-21

### Fixed

- alt

[Unreleased]: https://x/compare/v0.2.1...HEAD
[0.2.1]: https://x/releases/tag/v0.2.1
''';

    test('aus Unreleased wird die neue Version', () {
      final result = promoteUnreleased(
        changelog,
        version: '0.3.0',
        previous: '0.2.1',
        date: '2026-12-07',
        commits: const [],
        repoUrl: 'https://x',
      );

      expect(result, contains('## [Unreleased]\n\n## [0.3.0] - 2026-12-07'));
      expect(result, contains('[Unreleased]: https://x/compare/v0.3.0...HEAD'));
      expect(result, contains('[0.3.0]: https://x/releases/tag/v0.3.0'));
      expect(result, contains('[0.2.1]: https://x/releases/tag/v0.2.1'));
      expect(sectionFor(result, '0.3.0'), contains('Mails'));
      expect(sectionFor(result, '0.3.0'), isNot(contains('alt')));
    });

    test('leeres Unreleased wird aus den Commits gefüllt', () {
      final empty = changelog.replaceFirst(
        '### Fixed\n\n- **Mails** sehen wieder normal aus\n\n',
        '',
      );
      final result = promoteUnreleased(
        empty,
        version: '0.2.2',
        previous: '0.2.1',
        date: '2026-12-07',
        commits: const [
          ReleaseCommit('fix(messages): leerzeichen in mails'),
          ReleaseCommit('docs: egal'),
        ],
        repoUrl: 'https://x',
      );
      final section = sectionFor(result, '0.2.2');
      expect(section, contains('### Fixed'));
      expect(section, contains('- Leerzeichen in mails'));
      expect(section, isNot(contains('egal')));
    });

    test('Store-Texte ohne Markdown und gekürzt', () {
      final notes = storeNotes(
        '### Fixed\n\n- **Mails** mit `Code` und [Link](https://x)',
        maxLength: 500,
      );
      expect(notes, '• Mails mit Code und Link');

      final wrapped = storeNotes(
        '### Added\n\n- **Erster Punkt** ist\n  umbrochen\n- Zweiter\n\n'
        '### Fixed\n\n- Dritter',
        maxLength: 500,
      );
      expect(wrapped, '• Erster Punkt ist umbrochen\n• Zweiter\n• Dritter');

      final long = storeNotes('- ${'a' * 600}', maxLength: 500);
      expect(long.length, lessThanOrEqualTo(500));
      expect(long, endsWith('…'));
    });

    test('README-Links ziehen mit', () {
      expect(
        updateReadmeLinks(
          'releases/download/v0.2.1/Neurohelp-0.2.1-android.apk',
          from: '0.2.1',
          to: '0.3.0',
        ),
        'releases/download/v0.3.0/Neurohelp-0.3.0-android.apk',
      );
    });

    test('zieht auch das Versions-Abzeichen nach', () {
      expect(
        updateReadmeLinks(
          'img.shields.io/badge/Version-0.2.1-FF9800',
          from: '0.2.1',
          to: '0.3.0',
        ),
        'img.shields.io/badge/Version-0.3.0-FF9800',
      );
    });
  });
}
