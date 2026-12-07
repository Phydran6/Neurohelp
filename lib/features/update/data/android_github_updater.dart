import 'package:flutter/services.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/app_updater.dart';
import '../domain/update_status.dart';

/// Selbst-Update der GitHub-APK. Die Arbeit macht nativer Code
/// (`android/.../update/`), weil sie auch ohne laufendes Flutter
/// weitergehen muss – bei geschlossener App, nach einem Neustart.
class AndroidGithubUpdater implements AppUpdater {
  const AndroidGithubUpdater();

  static const _channel = MethodChannel('neurohelp/update');

  @override
  Future<UpdateStatus> status() => _status('status');

  @override
  Future<UpdateStatus> check() => _status('checkNow');

  @override
  Future<void> configure(UpdateMode mode) =>
      _call('configure', {'mode': mode.name});

  @override
  Future<void> checkInBackground() => _call('checkInBackground');

  @override
  Future<UpdateStart> install() async {
    try {
      final result = await _channel.invokeMethod<String>('install');
      return switch (result) {
        'started' => UpdateStart.started,
        'needsPermission' => UpdateStart.needsPermission,
        _ => UpdateStart.nothing,
      };
    } on PlatformException catch (error, stackTrace) {
      _log('Update ließ sich nicht starten', error, stackTrace);
      return UpdateStart.nothing;
    }
  }

  @override
  Future<void> openInstallPermission() => _call('openInstallPermission');

  @override
  Future<void> requestNotifications() => _call('requestNotifications');

  Future<UpdateStatus> _status(String method) async {
    try {
      final map = await _channel.invokeMapMethod<Object?, Object?>(method);
      return map == null ? UpdateStatus.unsupported : UpdateStatus.fromMap(map);
    } on PlatformException catch (error, stackTrace) {
      // Kein Netz o.ä. – dann eben der gespeicherte Stand.
      _log('Update-Prüfung fehlgeschlagen', error, stackTrace);
      if (method != 'status') return _status('status');
      return UpdateStatus.unsupported;
    } on MissingPluginException {
      return UpdateStatus.unsupported;
    }
  }

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException catch (error, stackTrace) {
      _log('Update: $method fehlgeschlagen', error, stackTrace);
    } on MissingPluginException {
      // Älterer nativer Teil – nichts zu tun.
    }
  }

  static void _log(String message, Object error, StackTrace stackTrace) =>
      AppLogger.error(
        message,
        scope: 'update',
        error: error,
        stackTrace: stackTrace,
      );
}
