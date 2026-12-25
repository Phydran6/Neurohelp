import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/features/capture/data/android_capture_bridge.dart';
import 'package:neurohelp/features/capture/domain/capture.dart';

/// Der Status aus dem nativen Teil.
///
/// Die Standard-APK von GitHub bringt den Benachrichtigungs-Zugriff nicht
/// mit (docs/APP-EINGANG.md). Dann darf „Aufgaben aus anderen Apps“ in den
/// Einstellungen gar nicht erst auftauchen – der Schalter würde ins Leere
/// führen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('neurohelp/capture');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Map<String, Object?> status) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') return status;
      return null;
    });
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('ohne Dienst im Build gilt das Lesen als nicht vorhanden', () async {
    answer({'available': false, 'enabled': true, 'accessGranted': true});

    final status = await const AndroidCaptureBridge().status();

    expect(status.supported, isFalse);
    expect(status.isActive, isFalse);
  });

  test('mit Dienst im Build kommt der echte Stand an', () async {
    answer({'available': true, 'enabled': true, 'accessGranted': false});

    final status = await const AndroidCaptureBridge().status();

    expect(status.supported, isTrue);
    expect(status.enabled, isTrue);
    expect(status.accessGranted, isFalse);
  });

  test('der Sprung schickt App und Benachrichtigung mit', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });

    final opened = await const AndroidCaptureBridge().openSource(
      const CaptureSource(
        app: CaptureApp(packageName: 'com.whatsapp', label: 'WhatsApp'),
        notificationId: 'abc',
      ),
    );

    expect(opened, isTrue);
    expect(calls.single.method, 'openSource');
    expect(calls.single.arguments, {'package': 'com.whatsapp', 'id': 'abc'});
  });

  test('ältere Builds ohne den Schlüssel gelten als vorhanden', () async {
    answer({'enabled': false, 'accessGranted': false});

    final status = await const AndroidCaptureBridge().status();

    expect(status.supported, isTrue);
  });
}
