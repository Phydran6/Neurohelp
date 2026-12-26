import 'package:flutter/foundation.dart';
import 'package:neurohelp/features/update/domain/app_updater.dart';

/// Ein Updater zum Fernsteuern. Voreingestellt: APK von GitHub, 0.9.0 ist
/// neu, alles erlaubt.
class FakeAppUpdater implements AppUpdater {
  FakeAppUpdater({
    this.source = UpdateSource.github,
    this.latest = const AppRelease(
      version: '0.9.0',
      pageUrl: 'https://github.com/Phydran6/Neurohelp/releases/tag/v0.9.0',
      notes: 'Neu\n\n• Etwas Schönes',
      sizeBytes: 23 * 1024 * 1024,
    ),
    this.isNewer = true,
    this.installAllowed = true,
    this.notificationsAllowed = true,
    this.reminder,
    this.openRequested = false,
  });

  UpdateSource source;
  AppRelease? latest;
  bool isNewer;
  bool installAllowed;
  bool notificationsAllowed;

  /// Was [autoCheck] als Nächstes meldet.
  String? reminder;
  bool openRequested;

  /// Lässt [check] scheitern.
  String? checkError;

  DateTime? lastCheck;
  final calls = <String>[];

  @override
  final ValueNotifier<AppRelease?> available = ValueNotifier(null);

  @override
  final ValueNotifier<InstallStatus> install = ValueNotifier(
    InstallStatus.idle,
  );

  @override
  VoidCallback? onOpenRequest;

  @override
  bool get isAvailable => true;

  @override
  Future<bool> takeOpenRequest() async {
    final requested = openRequested;
    openRequested = false;
    return requested;
  }

  @override
  Future<UpdateInfo> info() async => UpdateInfo(
    source: source,
    installed: '0.8.1 (77)',
    latest: latest,
    isNewer: isNewer,
    lastCheck: lastCheck,
    canSelfInstall: source == UpdateSource.github,
    installAllowed: installAllowed,
    notificationsAllowed: notificationsAllowed,
  );

  @override
  Future<UpdateInfo> check() async {
    calls.add('check');
    if (checkError != null) throw UpdateException(checkError!);
    lastCheck = DateTime(2026, 12, 26, 12);
    available.value = isNewer ? latest : null;
    return info();
  }

  @override
  Future<String?> autoCheck() async {
    calls.add('autoCheck');
    available.value = isNewer ? latest : null;
    final due = reminder;
    reminder = null;
    return due;
  }

  @override
  Future<void> setAutoCheck({required bool enabled}) async =>
      calls.add('setAutoCheck $enabled');

  @override
  Future<void> start() async {
    calls.add('start');
    install.value = const InstallStatus(
      InstallState.downloading,
      received: 5 * 1024 * 1024,
      total: 23 * 1024 * 1024,
    );
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
    install.value = InstallStatus.idle;
  }

  @override
  Future<void> refreshInstall() async {}

  @override
  Future<void> openInstallSettings() async => calls.add('openInstallSettings');

  @override
  Future<void> openNotificationSettings() async =>
      calls.add('openNotificationSettings');

  @override
  Future<void> requestNotifications() async =>
      calls.add('requestNotifications');
}
