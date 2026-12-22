import 'package:flutter/services.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/capture.dart';

/// Android: Der native Teil (`android/.../capture/`) liest die
/// Benachrichtigungen, auch bei geschlossener App, und hält sie bereit.
class AndroidCaptureBridge implements CaptureBridge {
  const AndroidCaptureBridge();

  static const _channel = MethodChannel('neurohelp/capture');

  @override
  Future<CaptureStatus> status() async {
    final map = await _invoke<Map<Object?, Object?>>('status');
    if (map == null) return CaptureStatus.unsupported;
    // Die Standard-APK von GitHub bringt den Benachrichtigungs-Zugriff nicht
    // mit (docs/APP-EINGANG.md). Ältere Builds schicken den Schlüssel nicht.
    if (map['available'] == false) return CaptureStatus.unsupported;
    return CaptureStatus(
      supported: true,
      enabled: map['enabled'] == true,
      accessGranted: map['accessGranted'] == true,
    );
  }

  @override
  Future<void> setEnabled({required bool enabled}) =>
      _invoke<void>('setEnabled', {'enabled': enabled});

  @override
  Future<void> openAccessSettings() => _invoke<bool>('openAccessSettings');

  @override
  Future<List<CaptureApp>> apps() async {
    final list = await _invoke<List<Object?>>('apps') ?? const [];
    return [
      for (final raw in list.whereType<Map<Object?, Object?>>())
        if (raw['package'] is String)
          CaptureApp(
            packageName: raw['package']! as String,
            label: raw['label'] is String
                ? raw['label']! as String
                : raw['package']! as String,
            mode: CaptureMode.values.firstWhere(
              (m) => m.name == raw['mode'],
              orElse: () => CaptureMode.off,
            ),
            lastSeen: raw['lastSeen'] is int
                ? DateTime.fromMillisecondsSinceEpoch(raw['lastSeen']! as int)
                : null,
          ),
    ];
  }

  @override
  Future<void> setMode(String packageName, CaptureMode mode) =>
      _invoke<void>('setMode', {'package': packageName, 'mode': mode.name});

  @override
  Future<List<CapturedItem>> items() async {
    final list = await _invoke<List<Object?>>('items') ?? const [];
    return [
      for (final raw in list.whereType<Map<Object?, Object?>>())
        if (raw['id'] is String && raw['package'] is String)
          CapturedItem(
            id: raw['id']! as String,
            packageName: raw['package']! as String,
            title: raw['title'] as String?,
            text: raw['text'] as String?,
            appLabel: raw['label'] as String?,
            mode: CaptureMode.values.firstWhere(
              (m) => m.name == raw['mode'],
              orElse: () => CaptureMode.suggest,
            ),
            postedAt: DateTime.fromMillisecondsSinceEpoch(
              (raw['postedAt'] as int?) ?? 0,
            ),
          ),
    ];
  }

  @override
  Future<void> remove(List<String> ids) =>
      _invoke<void>('remove', {'ids': ids});

  @override
  Future<CaptureApp?> launchableApp(String packageName) async {
    final label = await _invoke<String>('launchableLabel', {
      'package': packageName,
    });
    return label == null
        ? null
        : CaptureApp(packageName: packageName, label: label);
  }

  @override
  Future<bool> openSource(CaptureSource source) async =>
      await _invoke<bool>('openSource', {
        'package': source.app.packageName,
        'id': source.notificationId,
      }) ??
      false;

  @override
  Future<void> wipe() => _invoke<void>('wipe');

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error, stackTrace) {
      AppLogger.error(
        'App-Eingang: $method fehlgeschlagen',
        scope: 'capture',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
