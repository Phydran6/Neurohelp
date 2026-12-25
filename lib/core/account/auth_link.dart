/// Ob [uri] ein Link aus einer Mail von uns ist, den die App einlösen darf.
///
/// Jede App und jede Webseite kann `will.neurohelp.help://…` öffnen. Früher
/// nahm die App dabei auch **fertige Zugangs-Tokens** entgegen: Ein
/// präparierter Link hätte den User unbemerkt in ein fremdes Konto
/// gesetzt.
///
/// Jetzt zählt nur noch ein Einmal-Code (PKCE). Mit dem kann allein das Gerät
/// etwas anfangen, das die Mail selbst angefordert hat – das Gegenstück
/// liegt dort im Speicher. Ein untergeschobener Code läuft ins Leere.
bool isTrustedAuthLink(Uri uri) {
  if (uri.scheme != 'will.neurohelp.help' || uri.host != 'login-callback') {
    return false;
  }

  final code = uri.queryParameters['code'];
  if (code == null || code.isEmpty) return false;

  // Supabase prüft Tokens auch in der Form nach `#`. Beides zusammen kommt
  // in einem echten Link nie vor.
  final everything = '${uri.query}&${uri.fragment}';
  return !everything.contains('access_token') &&
      !everything.contains('refresh_token');
}
