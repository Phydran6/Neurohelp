import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/account/auth_link.dart';

/// Welche Links die App als Anmeldung einlöst.
///
/// **Anlass:** Fertige Tokens im Link wurden angenommen. Jede Webseite hätte
/// den User damit in ein fremdes Konto setzen können.
void main() {
  const base = 'will.neurohelp.help://login-callback';

  test('ein Einmal-Code aus der Mail geht', () {
    expect(isTrustedAuthLink(Uri.parse('$base?code=abc')), isTrue);
    expect(isTrustedAuthLink(Uri.parse('$base/?code=abc')), isTrue);
  });

  test('fertige Tokens gehen nicht – in keiner Schreibweise', () {
    for (final link in [
      '$base#access_token=a&refresh_token=b&expires_in=1&token_type=bearer',
      '$base?access_token=a&refresh_token=b',
      '$base?code=abc&access_token=a',
      '$base?code=abc#access_token=a&refresh_token=b',
    ]) {
      expect(isTrustedAuthLink(Uri.parse(link)), isFalse, reason: link);
    }
  });

  test('fremde Adressen und leere Links gehen nicht', () {
    for (final link in [
      base,
      '$base?code=',
      '$base?error=access_denied',
      'will.neurohelp.help://woanders?code=abc',
      'https://login-callback?code=abc',
    ]) {
      expect(isTrustedAuthLink(Uri.parse(link)), isFalse, reason: link);
    }
  });
}
