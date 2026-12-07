import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/links/mailto.dart';

void main() {
  group('mailtoUri', () {
    test('kodiert Leerzeichen als %20, nie als +', () {
      final uri = mailtoUri(
        to: 'praxis@example.org',
        subject: 'Termin für Montag',
        body: 'Hallo Frau Müller,\nich brauche einen Termin.',
      );
      final text = uri.toString();

      expect(text, isNot(contains('+')));
      expect(text, contains('subject=Termin%20f%C3%BCr%20Montag'));
      expect(text, contains('Hallo%20Frau%20M%C3%BCller%2C%0D%0Aich'));
      expect(text, startsWith('mailto:praxis@example.org?'));
    });

    test('ein echtes Pluszeichen bleibt ein Pluszeichen', () {
      final uri = mailtoUri(to: 'a@b.de', body: '1 + 1');
      expect(uri.toString(), contains('body=1%20%2B%201'));
      expect(Uri.decodeComponent(uri.query.split('=').last), '1 + 1');
    });

    test('ohne Betreff und Text kein Fragezeichen', () {
      expect(mailtoUri(to: ' a@b.de ').toString(), 'mailto:a@b.de');
    });

    test('die Adresse lässt sich wieder auslesen', () {
      expect(mailtoUri(to: 'a@b.de', subject: 'x').path, 'a@b.de');
    });
  });
}
