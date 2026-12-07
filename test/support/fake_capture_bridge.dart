import 'package:neurohelp/features/capture/domain/capture.dart';

/// Hält gelesene Benachrichtigungen im Speicher – wie der native Teil.
class FakeCaptureBridge extends NoCaptureBridge {
  FakeCaptureBridge(this.stored);

  final List<CapturedItem> stored;
  final removed = <String>[];
  bool wiped = false;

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
