import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/core/backup/backup_vault.dart';
import 'package:neurohelp/core/files/file_saver.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root, 'docs');

  @override
  Future<String?> getTemporaryPath() async => p.join(root, 'tmp');
}

/// Prüft, was wirklich auf der Platte liegt.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('neurohelp_test');
    Directory(p.join(root.path, 'docs')).createSync();
    Directory(p.join(root.path, 'tmp')).createSync();
    PathProviderPlatform.instance = _Paths(root.path);
  });

  tearDown(() => root.deleteSync(recursive: true));

  group('Standardplatz der Sicherung', () {
    const vault = DeviceBackupVault();
    Directory folder() =>
        Directory(p.join(root.path, 'docs', DeviceBackupVault.folderName));

    test('ersetzt die alte Datei und lässt keinen Entwurf liegen', () async {
      await vault.write(Uint8List.fromList([1]));
      final stored = await vault.write(Uint8List.fromList([2, 3]));

      expect(await vault.read(stored.path), [2, 3]);
      expect(folder().listSync(), hasLength(1));
    });

    test('gleichzeitige Sicherungen hinterlassen eine heile Datei', () async {
      await Future.wait([
        for (var i = 1; i <= 5; i++)
          vault.write(Uint8List.fromList(List.filled(5000, i))),
      ]);

      final bytes = await vault.read((await vault.latest())!.path);
      expect(bytes, hasLength(5000));
      expect(bytes.toSet(), hasLength(1));
      expect(folder().listSync(), hasLength(1));
    });

    test('Wegwerfen nimmt auch einen liegen gebliebenen Entwurf mit', () async {
      final stored = await vault.write(Uint8List.fromList([1]));
      File('${stored.path}.9.neu').writeAsBytesSync([1, 2]);

      await vault.clear();

      expect(await vault.latest(), isNull);
      expect(folder().listSync(), isEmpty);
    });
  });

  group('Zwischendateien beim Weitergeben', () {
    File place(String path, {required Duration age}) {
      final file = File(p.join(root.path, 'tmp', path));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('geheim');
      file.setLastModifiedSync(DateTime.now().subtract(age));
      return file;
    }

    test('alte verschwinden, frische und fremde bleiben', () async {
      final old = place('weitergabe/a.nhbackup', age: const Duration(hours: 2));
      final plugin = place('share_plus/a.txt', age: const Duration(hours: 2));
      final legacy = place(
        'neurohelp-sicherung-2026.nhbackup',
        age: const Duration(hours: 2),
      );
      final fresh = place('weitergabe/b.txt', age: Duration.zero);
      final foreign = place('andere.tmp', age: const Duration(days: 9));

      await const ShareFileSaver().clearLeftovers();

      expect(old.existsSync(), isFalse);
      expect(plugin.existsSync(), isFalse);
      expect(legacy.existsSync(), isFalse);
      expect(fresh.existsSync(), isTrue);
      expect(foreign.existsSync(), isTrue);
    });

    test('nach dem Weitergeben liegt die Datei im eigenen Ordner', () async {
      const channel = MethodChannel('dev.fluttercommunity.plus/share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => 'ok');
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      try {
        await const ShareFileSaver().save(fileName: 'x.txt', content: 'hallo');
      } on Object {
        // Ob das System-Blatt aufgeht, hängt am Rechner, auf dem der Test
        // läuft. Hier zählt nur, wo die Datei liegt.
      }

      final file = File(p.join(root.path, 'tmp', 'weitergabe', 'x.txt'));
      expect(file.readAsStringSync(), 'hallo');

      await const ShareFileSaver().clearLeftovers(olderThan: Duration.zero);
      expect(file.existsSync(), isFalse);
    });
  });
}
