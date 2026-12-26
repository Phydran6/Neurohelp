import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/config/app_version.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/app_updater.dart';

/// App-Update aus dem GitHub-Release.
///
/// Die Arbeit macht nativer Code (`android/.../update/`), weil sie auch ohne
/// laufendes Flutter weitergehen muss – die tägliche Prüfung bei
/// geschlossener App, der Download, die Installation.
class AndroidGithubUpdater implements AppUpdater {
  AndroidGithubUpdater() {
    _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('neurohelp/update');

  /// So oft wird nachgesehen, solange etwas läuft. Der Download meldet
  /// seinen Fortschritt nicht von selbst.
  static const _pollInterval = Duration(milliseconds: 800);

  final _available = ValueNotifier<AppRelease?>(null);
  final _install = ValueNotifier<InstallStatus>(InstallStatus.idle);
  Timer? _poll;

  @override
  VoidCallback? onOpenRequest;

  @override
  bool get isAvailable => true;

  @override
  ValueListenable<AppRelease?> get available => _available;

  @override
  ValueListenable<InstallStatus> get install => _install;

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'install':
        final map = call.arguments;
        if (map is Map) _apply(InstallStatus.fromMap(map));
      case 'open':
        onOpenRequest?.call();
    }
  }

  void _apply(InstallStatus status) {
    _install.value = status;
    if (status.isActive) {
      _poll ??= Timer.periodic(
        _pollInterval,
        (_) => unawaited(refreshInstall()),
      );
    } else {
      _poll?.cancel();
      _poll = null;
    }
  }

  @override
  Future<bool> takeOpenRequest() async =>
      await _call<bool>('takeOpenRequest') ?? false;

  @override
  Future<UpdateInfo> info() async =>
      _read(await _call<Map<Object?, Object?>>('info') ?? const {});

  @override
  Future<UpdateInfo> check() async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>('check');
      return _read(map ?? const {});
    } on PlatformException catch (error, stackTrace) {
      _log('Prüfung fehlgeschlagen', error, stackTrace);
      throw UpdateException(
        error.message ?? 'Das Nachsehen hat nicht geklappt.',
      );
    }
  }

  @override
  Future<String?> autoCheck() async {
    final version = await _call<String>('autoCheck');
    await info();
    return version;
  }

  @override
  Future<void> setAutoCheck({required bool enabled}) =>
      _call<void>('setAutoCheck', enabled);

  @override
  Future<void> start() async {
    if (_install.value.isBusy) return;
    try {
      await _channel.invokeMethod<void>('start');
    } on PlatformException catch (error, stackTrace) {
      _log('Update ließ sich nicht starten', error, stackTrace);
      _apply(InstallStatus(InstallState.failed, message: error.message));
      return;
    }
    await refreshInstall();
  }

  @override
  Future<void> cancel() async {
    await _call<void>('cancel');
    await refreshInstall();
  }

  @override
  Future<void> refreshInstall() async {
    final map = await _call<Map<Object?, Object?>>('progress');
    if (map != null) _apply(InstallStatus.fromMap(map));
  }

  @override
  Future<void> openInstallSettings() => _call<void>('openInstallSettings');

  @override
  Future<void> openNotificationSettings() =>
      _call<void>('openNotificationSettings');

  @override
  Future<void> requestNotifications() => _call<void>('requestNotifications');

  /// Liest den Stand und hält [available] auf dem Laufenden.
  UpdateInfo _read(Map<Object?, Object?> map) {
    final info = parseUpdateInfo(map);
    _available.value = info.isNewer ? info.latest : null;
    return info;
  }

  /// Ruft den nativen Teil. Ein Fehler steht danach im Protokoll und das
  /// Ergebnis ist `null` – die App läuft auch ohne Updates.
  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error, stackTrace) {
      _log('$method fehlgeschlagen', error, stackTrace);
    } on MissingPluginException catch (error, stackTrace) {
      _log('$method fehlt im nativen Teil', error, stackTrace);
    }
    return null;
  }

  static void _log(String message, Object error, StackTrace stackTrace) =>
      AppLogger.error(
        message,
        scope: 'update',
        error: error,
        stackTrace: stackTrace,
      );
}

/// Übersetzt die Antwort des nativen Teils (`UpdateCheck.info`).
@visibleForTesting
UpdateInfo parseUpdateInfo(Map<Object?, Object?> map) {
  final lastCheck = map['lastCheck'];
  final raw = map['latest'];
  AppRelease? latest;
  if (raw is Map) {
    final size = raw['size'];
    latest = AppRelease(
      version: '${raw['version'] ?? ''}',
      pageUrl: '${raw['page'] ?? ''}',
      notes: readableNotes('${raw['notes'] ?? ''}'),
      published: DateTime.tryParse('${raw['published'] ?? ''}')?.toLocal(),
      sizeBytes: size is int && size > 0 ? size : null,
    );
  }
  return UpdateInfo(
    source: map['fromPlay'] == true
        ? UpdateSource.playStore
        : UpdateSource.github,
    installed: AppVersion.label,
    latest: latest,
    isNewer: latest != null && map['newer'] == true,
    lastCheck: lastCheck is int
        ? DateTime.fromMillisecondsSinceEpoch(lastCheck)
        : null,
    canSelfInstall: map['selfInstall'] == true,
    installAllowed: map['installAllowed'] == true,
    notificationsAllowed: map['notificationsAllowed'] != false,
  );
}
