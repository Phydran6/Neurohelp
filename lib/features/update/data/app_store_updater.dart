import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/config/app_version.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/app_updater.dart';

/// iPhone: fragt den App Store, ob es eine neuere Version gibt.
///
/// Installieren kann eine iOS-App sich nicht selbst – das darf nur der App
/// Store, und der macht es bei eingeschalteten automatischen Updates auch
/// von allein. Diese Klasse sagt nur Bescheid.
///
/// Gefragt wird die öffentliche Suche von Apple, ohne Konto und ohne
/// Kennung des Users – nur mit der Kennung der App.
class AppStoreUpdater implements AppUpdater {
  AppStoreUpdater({
    http.Client? client,
    String? currentVersion,
    DateTime Function() now = DateTime.now,
    Future<File> Function()? memory,
  }) : _client = client ?? http.Client(),
       _current = currentVersion ?? AppVersion.name,
       _now = now,
       _memory = memory ?? _defaultMemory;

  static const _bundleId = 'will.neurohelp.help';

  final http.Client _client;
  final String _current;
  final DateTime Function() _now;

  /// Merkt sich, an welche Version an welchem Tag erinnert wurde. Eine
  /// kleine Datei statt der Einstellungen: Es ist keine Wahl des Users und
  /// hat in seiner Sicherung nichts zu suchen.
  final Future<File> Function() _memory;

  final _available = ValueNotifier<AppRelease?>(null);
  final _install = ValueNotifier<InstallStatus>(InstallStatus.idle);
  AppRelease? _latest;
  DateTime? _lastCheck;
  bool _autoCheck = true;

  static Future<File> _defaultMemory() async =>
      File(p.join((await getApplicationSupportDirectory()).path, 'update.txt'));

  @override
  bool get isAvailable => true;

  @override
  ValueListenable<AppRelease?> get available => _available;

  @override
  ValueListenable<InstallStatus> get install => _install;

  @override
  set onOpenRequest(VoidCallback? callback) {}

  @override
  Future<bool> takeOpenRequest() async => false;

  @override
  Future<UpdateInfo> info() async => UpdateInfo(
    source: UpdateSource.appStore,
    installed: AppVersion.label,
    latest: _latest,
    isNewer: _available.value != null,
    lastCheck: _lastCheck,
  );

  @override
  Future<UpdateInfo> check() async {
    final AppRelease release;
    try {
      release = await _fetch();
    } on UpdateException {
      rethrow;
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'App-Store-Abfrage fehlgeschlagen',
        scope: 'update',
        error: error,
        stackTrace: stackTrace,
      );
      throw const UpdateException('Der App Store ist gerade nicht erreichbar.');
    }
    _latest = release;
    _lastCheck = _now();
    _available.value = isNewerVersion(release.version, _current)
        ? release
        : null;
    return info();
  }

  Future<AppRelease> _fetch() async {
    final response = await _client
        .get(
          Uri.https('itunes.apple.com', '/lookup', {
            'bundleId': _bundleId,
            'country': 'de',
            // Ohne das liefert Apple gelegentlich eine Stunden alte Antwort.
            't': _now().millisecondsSinceEpoch.toString(),
          }),
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw UpdateException(
        'Der App Store antwortet mit ${response.statusCode}.',
      );
    }

    // Als UTF-8 lesen: Apple nennt keinen Zeichensatz, und ohne wären die
    // Umlaute in den Notizen kaputt.
    final json = jsonDecode(utf8.decode(response.bodyBytes));
    final results = json is Map ? json['results'] : null;
    final app = results is List && results.isNotEmpty ? results.first : null;
    final version = app is Map ? app['version'] : null;
    final url = app is Map ? app['trackViewUrl'] : null;
    if (app is! Map || version is! String || url is! String) {
      throw const UpdateException(
        'Im App Store ist Neurohelp gerade nicht zu finden.',
      );
    }
    final notes = app['releaseNotes'];
    return AppRelease(
      version: version,
      pageUrl: url,
      notes: notes is String ? notes.trim() : '',
      published: DateTime.tryParse(
        '${app['currentVersionReleaseDate'] ?? ''}',
      )?.toLocal(),
    );
  }

  @override
  Future<String?> autoCheck() async {
    if (!_autoCheck) return null;
    final now = _now();
    final last = _lastCheck;
    if (last == null || now.difference(last).abs() >= const Duration(days: 1)) {
      try {
        await check();
      } on UpdateException {
        return null; // Beim nächsten Öffnen klappt es.
      }
    }
    final version = _available.value?.version;
    if (version == null) return null;

    final reminder = '$version ${now.year}-${now.month}-${now.day}';
    try {
      final file = await _memory();
      if (file.existsSync() && await file.readAsString() == reminder) {
        return null;
      }
      await file.writeAsString(reminder);
    } on IOException {
      // Lieber gar nicht erinnern als bei jedem Öffnen.
      return null;
    }
    return version;
  }

  @override
  Future<void> setAutoCheck({required bool enabled}) async =>
      _autoCheck = enabled;

  @override
  Future<void> start() async {}

  @override
  Future<void> cancel() async {}

  @override
  Future<void> refreshInstall() async {}

  @override
  Future<void> openInstallSettings() async {}

  @override
  Future<void> openNotificationSettings() async {}

  @override
  Future<void> requestNotifications() async {}
}
