import '../../../core/update/update_mode.dart';

export '../../../core/update/update_mode.dart';

/// Was gerade mit einem Update passiert.
enum UpdateState { idle, downloading, installing, waitingForUser, failed }

/// Der Stand, so wie ihn die Oberfläche braucht.
class UpdateStatus {
  const UpdateStatus({
    required this.supported,
    this.mode = UpdateMode.auto,
    this.current = '',
    this.available,
    this.notes,
    this.sizeBytes = 0,
    this.state = UpdateState.idle,
    this.progress,
    this.error,
    this.lastCheck,
    this.canInstallPackages = true,
    this.canChooseMode = false,
    this.storeName,
  });

  /// Nichts zu tun: kein Weg zu Updates auf dieser Installation.
  static const UpdateStatus unsupported = UpdateStatus(supported: false);

  /// Ob es auf dieser Installation einen Update-Weg gibt.
  final bool supported;

  final UpdateMode mode;
  final String current;

  /// Neuere Version, falls es eine gibt.
  final String? available;
  final String? notes;
  final int sizeBytes;
  final UpdateState state;

  /// 0 bis 1 beim Laden, sonst `null`.
  final double? progress;
  final String? error;
  final DateTime? lastCheck;

  /// Android: ob „Unbekannte Apps installieren" für Neurohelp erlaubt ist.
  final bool canInstallPackages;

  /// Nur die GitHub-APK lässt zwischen automatisch und manuell wählen.
  final bool canChooseMode;

  /// „App Store", wenn das Update dort liegt. `null` bei der GitHub-APK.
  final String? storeName;

  bool get hasUpdate => available != null;

  bool get isBusy =>
      state == UpdateState.downloading || state == UpdateState.installing;

  factory UpdateStatus.fromMap(Map<Object?, Object?> map) {
    T? pick<T>(String key) {
      final value = map[key];
      return value is T ? value : null;
    }

    final lastCheck = pick<int>('lastCheck');
    return UpdateStatus(
      supported: pick<bool>('supported') ?? false,
      canChooseMode: pick<bool>('supported') ?? false,
      mode: UpdateMode.values.firstWhere(
        (m) => m.name == pick<String>('mode'),
        orElse: () => UpdateMode.manual,
      ),
      current: pick<String>('current') ?? '',
      available: pick<String>('available'),
      notes: pick<String>('notes'),
      sizeBytes: pick<int>('size') ?? 0,
      state: UpdateState.values.firstWhere(
        (s) => s.name == pick<String>('state'),
        orElse: () => UpdateState.idle,
      ),
      progress: pick<double>('progress'),
      error: pick<String>('error'),
      lastCheck: lastCheck == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastCheck),
      canInstallPackages: pick<bool>('canInstallPackages') ?? true,
    );
  }
}

/// Was nach „Jetzt aktualisieren" passiert ist.
enum UpdateStart {
  /// Läuft. Fortschritt über den Status.
  started,

  /// Zuerst muss „Unbekannte Apps installieren" erlaubt werden. Die
  /// Systemeinstellung ist schon offen.
  needsPermission,

  /// Der Store ist offen – der Rest passiert dort.
  openedStore,

  /// Es gab nichts zu aktualisieren, oder es ging nicht.
  nothing,
}

/// Vergleicht zwei Versionsnummern nach Semantic Versioning.
///
/// `true`, wenn [candidate] neuer ist als [current]. Unlesbares gilt nie als
/// neuer – lieber ein Update verpassen als eins anbieten, das keins ist.
bool isNewerVersion(String candidate, String current) {
  List<int>? parse(String text) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(text.trim());
    if (match == null) return null;
    return [for (var i = 1; i <= 3; i++) int.parse(match.group(i)!)];
  }

  final a = parse(candidate);
  final b = parse(current);
  if (a == null) return false;
  if (b == null) return true;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  // Gleiche Nummer: die fertige Fassung ist neuer als die Vorabversion.
  return !candidate.contains('-') && current.contains('-');
}
