import 'dart:ui';

/// Der Weg hinüber in die Claude-App (Konzept, Abschnitt 17a).
///
/// Neurohelp meldet sich dabei **nirgends** an und bekommt keine
/// Zugangsdaten zu sehen: Der User fragt selbst, in Anthropics eigener App,
/// mit seinem eigenen Konto. Nur so ist ein Claude-Abo für eine fremde App
/// erlaubt nutzbar.
abstract interface class ClaudeApp {
  /// Reicht [text] über das Teilen-Blatt des Systems weiter.
  ///
  /// [origin] ist der Bereich, aus dem das Blatt aufklappt – auf dem iPad ein
  /// Pflichtwert. Liefert `false`, wenn sich das Blatt nicht öffnen ließ.
  Future<bool> share(String text, {Rect? origin});

  /// Öffnet Claude mit einem leeren Chat – als App oder im Browser.
  Future<bool> open();
}

/// Tut nichts – für Tests und Plattformen ohne Teilen-Blatt.
class NoClaudeApp implements ClaudeApp {
  const NoClaudeApp();

  @override
  Future<bool> share(String text, {Rect? origin}) async => false;

  @override
  Future<bool> open() async => false;
}
