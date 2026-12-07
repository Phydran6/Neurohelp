import 'package:flutter/services.dart';

import '../../../core/logging/app_logger.dart';
import '../domain/call_companion.dart';
import '../domain/call_plan.dart';

/// Die Anrufbegleitung auf Android: ein kleines Fenster über der
/// Telefon-App (Konzept, Abschnitt 8a). Gebaut ist es nativ
/// (`android/.../overlay/CallOverlay.kt`) – Flutter kann nicht über andere
/// Apps zeichnen.
///
/// Geteilter Bildschirm braucht keinen eigenen Code: Android bietet ihn
/// selbst an, und die Stichpunkte stehen dann ohnehin auf dem Bildschirm
/// der App.
class AndroidOverlayCompanion implements CallCompanion {
  const AndroidOverlayCompanion();

  static const _channel = MethodChannel('neurohelp/call_overlay');

  @override
  List<CompanionStyle> get availableStyles => const [
    CompanionStyle.overlay,
    CompanionStyle.splitScreen,
  ];

  @override
  bool get supportsLiveNotes => true;

  @override
  Future<bool> get isPermissionGranted async =>
      await _invoke<bool>('isPermissionGranted') ?? false;

  @override
  Future<bool> requestPermission() async {
    await _invoke<bool>('requestPermission');
    // Die Systemeinstellung ist offen; ob der User zustimmt, weiß die App
    // erst, wenn er zurückkommt. Dann fragt sie neu nach.
    return isPermissionGranted;
  }

  @override
  Future<void> show(CallPlan plan, {required CompanionStyle style}) async {
    if (style != CompanionStyle.overlay) return;
    await _invoke<bool>('show', {
      'title': plan.contactName ?? plan.category,
      'goal': plan.goal,
      'points': plan.talkingPoints,
      'note': plan.note ?? '',
    });
  }

  @override
  Future<void> update(CallPlan plan) =>
      show(plan, style: CompanionStyle.overlay);

  @override
  Future<void> hide() async => _invoke<String>('hide');

  @override
  Future<String> takeNote() async => await _invoke<String>('takeNote') ?? '';

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error, stackTrace) {
      AppLogger.error(
        'Anrufbegleitung: $method fehlgeschlagen',
        scope: 'calls',
        error: error,
        stackTrace: stackTrace,
      );
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
