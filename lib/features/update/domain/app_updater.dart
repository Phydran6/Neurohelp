import 'package:flutter/foundation.dart';

import 'app_release.dart';
import 'install_status.dart';

export 'app_release.dart';
export 'install_status.dart';

/// Neue Versionen erkennen und anbieten (docs/UPDATES.md).
///
/// Drei Umsetzungen, je nachdem, woher die App kommt:
///  - Android: fragt GitHub, erinnert einmal am Tag und spielt das Update
///    auf Knopfdruck ein – auch wenn die App dabei geschlossen wird.
///  - iPhone: fragt den App Store und schickt dorthin.
///  - Tests und alles andere: tut nichts.
abstract interface class AppUpdater {
  /// Ob es auf dieser Installation überhaupt etwas zu zeigen gibt.
  bool get isAvailable;

  /// Eine neuere Version, sobald eine bekannt ist – für den Punkt an den
  /// Einstellungen.
  ValueListenable<AppRelease?> get available;

  /// Fortschritt und Ergebnis der Installation.
  ValueListenable<InstallStatus> get install;

  /// Wird aufgerufen, wenn jemand eine Update-Benachrichtigung antippt,
  /// während die App läuft. Danach [takeOpenRequest] fragen.
  set onOpenRequest(VoidCallback? callback);

  /// Ob die App über eine Update-Benachrichtigung geöffnet wurde. Antwortet
  /// je Tippen nur einmal mit `true`.
  Future<bool> takeOpenRequest();

  /// Der gespeicherte Stand, ohne Netz.
  Future<UpdateInfo> info();

  /// Fragt jetzt nach. Wirft [UpdateException], wenn das nicht geht.
  Future<UpdateInfo> check();

  /// Die tägliche Prüfung. Gibt die Version zurück, wenn heute noch nicht an
  /// sie erinnert wurde. Fehler bleiben still.
  Future<String?> autoCheck();

  /// Schaltet die tägliche Prüfung ein oder aus.
  Future<void> setAutoCheck({required bool enabled});

  /// Lädt die neueste Version und spielt sie ein. Fehler landen in
  /// [install], nicht als Ausnahme.
  Future<void> start();

  /// Bricht einen laufenden Download ab.
  Future<void> cancel();

  /// Holt den Stand eines Updates, das bei geschlossener App weiterlief.
  Future<void> refreshInstall();

  /// Öffnet die Systemeinstellung „Unbekannte Apps installieren".
  Future<void> openInstallSettings();

  /// Öffnet die Benachrichtigungs-Einstellungen von Neurohelp.
  Future<void> openNotificationSettings();

  /// Fragt (ab Android 13) nach der Erlaubnis für Benachrichtigungen und
  /// wartet auf die Antwort.
  Future<void> requestNotifications();
}

/// Kein Update-Weg – für Tests.
class NoAppUpdater implements AppUpdater {
  const NoAppUpdater();

  @override
  bool get isAvailable => false;

  @override
  ValueListenable<AppRelease?> get available => const _Fixed(null);

  @override
  ValueListenable<InstallStatus> get install =>
      const _Fixed(InstallStatus.idle);

  @override
  set onOpenRequest(VoidCallback? callback) {}

  @override
  Future<bool> takeOpenRequest() async => false;

  @override
  Future<UpdateInfo> info() async =>
      const UpdateInfo(source: UpdateSource.github, installed: '');

  @override
  Future<UpdateInfo> check() => info();

  @override
  Future<String?> autoCheck() async => null;

  @override
  Future<void> setAutoCheck({required bool enabled}) async {}

  @override
  Future<void> start() async {}

  @override
  Future<void> cancel() async {}

  @override
  Future<void> refreshInstall() async {}

  @override
  Future<void> openInstallSettings() async {}

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<void> requestNotifications() async {}
}

/// Ein Wert, der sich nie ändert.
class _Fixed<T> implements ValueListenable<T> {
  const _Fixed(this.value);

  @override
  final T value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
