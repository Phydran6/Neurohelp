import 'package:neurohelp/features/capture/domain/capture.dart';

/// Hält gelesene Benachrichtigungen im Speicher – wie der native Teil.
class FakeCaptureBridge extends NoCaptureBridge {
  FakeCaptureBridge(this.stored);

  final List<CapturedItem> stored;
  final removed = <String>[];
  bool wiped = false;

  /// Was auf dem Gerät installiert ist: Paketname → Name.
  final installed = <String, String>{};
  final opened = <CaptureSource>[];
  bool openWorks = true;

  @override
  Future<CaptureApp?> launchableApp(String packageName) async {
    final label = installed[packageName];
    return label == null
        ? null
        : CaptureApp(packageName: packageName, label: label);
  }

  @override
  Future<bool> openSource(CaptureSource source) async {
    opened.add(source);
    return openWorks;
  }

  @override
  Future<List<CapturedItem>> items() async => List.of(stored);

  @override
  Future<void> remove(List<String> ids) async {
    removed.addAll(ids);
    stored.removeWhere((i) => ids.contains(i.id));
  }

  @override
  Future<void> wipe() async => wiped = true;
}
