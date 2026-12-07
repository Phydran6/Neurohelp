import 'update_status.dart';

/// Neue Versionen erkennen und anbieten (docs/UPDATES.md).
///
/// Drei Umsetzungen, je nachdem, woher die App kommt:
///  - Android-APK von GitHub: sucht, lädt und installiert selbst – auch im
///    Hintergrund bei geschlossener App.
///  - iPhone: fragt den App Store und schickt dorthin.
///  - alles andere (Play-Version, Tests): tut nichts.
abstract interface class AppUpdater {
  /// Der aktuelle Stand, ohne nachzufragen.
  Future<UpdateStatus> status();

  /// Fragt jetzt nach einer neuen Version.
  Future<UpdateStatus> check();

  /// Stellt ein, wie Updates ankommen, und plant die Prüfung im Hintergrund.
  Future<void> configure(UpdateMode mode);

  /// Stößt eine Prüfung an, ohne darauf zu warten – beim App-Start.
  Future<void> checkInBackground();

  /// „Jetzt aktualisieren".
  Future<UpdateStart> install();

  /// Öffnet die Systemeinstellung „Unbekannte Apps installieren".
  Future<void> openInstallPermission();

  /// Fragt (ab Android 13) nach der Erlaubnis für Benachrichtigungen.
  Future<void> requestNotifications();
}

/// Kein Update-Weg – Tests und die Play-Version.
class NoAppUpdater implements AppUpdater {
  const NoAppUpdater();

  @override
  Future<UpdateStatus> status() async => UpdateStatus.unsupported;

  @override
  Future<UpdateStatus> check() async => UpdateStatus.unsupported;

  @override
  Future<void> configure(UpdateMode mode) async {}

  @override
  Future<void> checkInBackground() async {}

  @override
  Future<UpdateStart> install() async => UpdateStart.nothing;

  @override
  Future<void> openInstallPermission() async {}

  @override
  Future<void> requestNotifications() async {}
}
