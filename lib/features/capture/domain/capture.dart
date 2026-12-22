/// Aufgaben aus anderen Apps (docs/APP-EINGANG.md).
///
/// Neurohelp liest auf Wunsch die Benachrichtigungen ausgewählter Apps –
/// Mail, WhatsApp, was der User will – und macht daraus Vorschläge für
/// „Aufgabe sortieren". Alles bleibt auf dem Gerät.
///
/// Nur Android: iOS erlaubt keiner App, Benachrichtigungen oder Mails
/// anderer Apps zu lesen.
library;

/// Was mit den Benachrichtigungen einer App passiert.
enum CaptureMode {
  /// Wird nicht gelesen.
  off,

  /// Landet als Vorschlag in „Aufgabe sortieren". Antippen macht eine
  /// Aufgabe daraus, wegwischen verwirft ihn.
  suggest,

  /// Wird sofort eine eigene Aufgabe.
  task,
}

/// Eine App, die Benachrichtigungen schicken kann.
class CaptureApp {
  const CaptureApp({
    required this.packageName,
    required this.label,
    this.mode = CaptureMode.off,
    this.lastSeen,
  });

  final String packageName;
  final String label;
  final CaptureMode mode;

  /// Wann sie zuletzt eine Benachrichtigung geschickt hat – nur bekannt,
  /// wenn der Zugriff schon an war.
  final DateTime? lastSeen;

  CaptureApp copyWith({CaptureMode? mode}) => CaptureApp(
    packageName: packageName,
    label: label,
    mode: mode ?? this.mode,
    lastSeen: lastSeen,
  );
}

/// Woher eine Aufgabe kam.
class CaptureSource {
  const CaptureSource({required this.app, this.notificationId});

  final CaptureApp app;

  /// Id der Benachrichtigung ([CapturedItem.id]). Fehlt bei Aufgaben aus
  /// älteren Versionen – dann geht es nur in die App.
  final String? notificationId;
}

/// Eine gelesene Benachrichtigung.
class CapturedItem {
  const CapturedItem({
    required this.id,
    required this.packageName,
    required this.postedAt,
    this.title,
    this.text,
    this.appLabel,
    this.mode = CaptureMode.suggest,
  });

  final String id;
  final String packageName;

  /// Name der App, aus der es kam – „Gmail", „WhatsApp".
  final String? appLabel;

  /// Was der User für diese App eingestellt hat.
  final CaptureMode mode;
  final String? title;
  final String? text;
  final DateTime postedAt;

  /// Ein Titel für die Aufgabe. Kurz – der volle Text steht im Protokoll.
  String taskTitle() {
    final head = (title ?? '').trim();
    final body = (text ?? '').trim();
    final raw = head.isNotEmpty && body.isNotEmpty
        ? '$head: $body'
        : (head.isNotEmpty ? head : body);
    final line = raw.replaceAll(RegExp(r'\s+'), ' ');
    final fallback = appLabel == null ? 'Aus einer App' : 'Aus $appLabel';
    if (line.isEmpty) return fallback;
    return line.length <= 80 ? line : '${line.substring(0, 77).trimRight()}…';
  }
}

/// Stand des Lesens.
class CaptureStatus {
  const CaptureStatus({
    required this.supported,
    this.enabled = false,
    this.accessGranted = false,
  });

  static const unsupported = CaptureStatus(supported: false);

  /// Ob das Gerät das überhaupt kann (nur Android).
  final bool supported;

  /// Der Hauptschalter in Neurohelp.
  final bool enabled;

  /// Ob Android den Zugriff auf Benachrichtigungen erlaubt hat.
  final bool accessGranted;

  /// Liest gerade tatsächlich mit.
  bool get isActive => supported && enabled && accessGranted;
}

/// Die Verbindung zum nativen Teil, der die Benachrichtigungen liest.
abstract interface class CaptureBridge {
  Future<CaptureStatus> status();

  Future<void> setEnabled({required bool enabled});

  /// Öffnet die Systemeinstellung „Zugriff auf Benachrichtigungen".
  Future<void> openAccessSettings();

  Future<List<CaptureApp>> apps();

  Future<void> setMode(String packageName, CaptureMode mode);

  /// Was seit dem letzten Abholen gelesen wurde.
  Future<List<CapturedItem>> items();

  /// Entfernt abgeholte oder verworfene Einträge.
  Future<void> remove(List<String> ids);

  /// Die App hinter einem Paketnamen – oder `null`, wenn sie sich hier nicht
  /// öffnen lässt (deinstalliert, anderes Gerät, iOS).
  Future<CaptureApp?> launchableApp(String packageName);

  /// Springt zur Nachricht hinter der Benachrichtigung. Geht das nicht mehr,
  /// öffnet sich die App. `false`, wenn beides nicht geklappt hat.
  Future<bool> openSource(CaptureSource source);

  /// Alles weg – für „Konto löschen".
  Future<void> wipe();
}

/// Kein Lesen – iOS, Tests.
class NoCaptureBridge implements CaptureBridge {
  const NoCaptureBridge();

  @override
  Future<CaptureStatus> status() async => CaptureStatus.unsupported;

  @override
  Future<void> setEnabled({required bool enabled}) async {}

  @override
  Future<void> openAccessSettings() async {}

  @override
  Future<List<CaptureApp>> apps() async => const [];

  @override
  Future<void> setMode(String packageName, CaptureMode mode) async {}

  @override
  Future<List<CapturedItem>> items() async => const [];

  @override
  Future<void> remove(List<String> ids) async {}

  @override
  Future<CaptureApp?> launchableApp(String packageName) async => null;

  @override
  Future<bool> openSource(CaptureSource source) async => false;

  @override
  Future<void> wipe() async {}
}
