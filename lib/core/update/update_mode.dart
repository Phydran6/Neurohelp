// Liegt in `core`, weil die Einstellungen davon abhängen – wie
// CompanionStyle. Die eigentliche Update-Logik steht unter
// lib/features/update/.

/// Wie neue Versionen ankommen (docs/UPDATES.md).
///
/// Nur für die Android-APK von GitHub wählbar. Auf dem iPhone aktualisiert
/// der App Store, in der Play-Version Google Play – dort hat die App selbst
/// nichts zu entscheiden.
enum UpdateMode {
  /// Im WLAN still laden und einspielen. Danach eine einzige, leise
  /// Benachrichtigung: „aktualisiert".
  auto,

  /// Bescheid geben, wenn etwas Neues da ist. Aktualisiert wird erst auf
  /// Knopfdruck.
  manual,

  /// Gar nicht nachsehen.
  off,
}
