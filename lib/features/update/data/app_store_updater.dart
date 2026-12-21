import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/app_version.dart';
import '../../../core/logging/app_logger.dart';
import '../domain/app_updater.dart';
import '../domain/update_status.dart';

/// iPhone: fragt den App Store, ob es eine neuere Version gibt.
///
/// Installieren kann eine iOS-App sich nicht selbst – das darf nur der App
/// Store, und der macht es bei eingeschalteten automatischen Updates auch
/// von allein. Diese Klasse sagt nur Bescheid und öffnet die Store-Seite.
///
/// Gefragt wird die öffentliche Suche von Apple, ohne Konto und ohne
/// Kennung des Users – nur mit der Kennung der App.
class AppStoreUpdater implements AppUpdater {
  AppStoreUpdater({http.Client? client, String? currentVersion})
    : _client = client ?? http.Client(),
      _current = currentVersion ?? AppVersion.name;

  static const _bundleId = 'will.neurohelp.help';

  final http.Client _client;
  final String _current;

  UpdateStatus _last = const UpdateStatus(supported: false);
  Uri? _storeUrl;

  @override
  Future<UpdateStatus> status() async => _last;

  @override
  Future<UpdateStatus> check() async {
    try {
      final response = await _client
          .get(
            Uri.https('itunes.apple.com', '/lookup', {
              'bundleId': _bundleId,
              'country': 'de',
              // Ohne das liefert Apple gelegentlich eine Stunden alte Antwort.
              't': DateTime.now().millisecondsSinceEpoch.toString(),
            }),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return _last;

      final json = jsonDecode(response.body);
      final results = json is Map ? json['results'] : null;
      if (results is! List || results.isEmpty || results.first is! Map) {
        return _last;
      }
      final app = results.first as Map;
      final version = app['version'];
      final url = app['trackViewUrl'];
      if (version is! String || url is! String) return _last;

      final parsed = Uri.tryParse(url);
      // Nur eine Apple-Adresse öffnen, nie etwas Beliebiges aus einer
      // Antwort.
      _storeUrl =
          parsed != null &&
              parsed.scheme == 'https' &&
              (parsed.host == 'apple.com' || parsed.host.endsWith('.apple.com'))
          ? parsed
          : null;

      _last = UpdateStatus(
        supported: true,
        current: _current,
        available: isNewerVersion(version, _current) ? version : null,
        notes: app['releaseNotes'] is String
            ? app['releaseNotes'] as String
            : null,
        lastCheck: DateTime.now(),
        storeName: 'App Store',
      );
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'App-Store-Abfrage fehlgeschlagen',
        scope: 'update',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return _last;
  }

  @override
  Future<void> configure(UpdateMode mode) async {}

  @override
  Future<void> checkInBackground() async => unawaited(check());

  @override
  Future<UpdateStart> install() async {
    final url = _storeUrl;
    if (url == null) return UpdateStart.nothing;
    try {
      final opened = await launchUrl(url, mode: LaunchMode.externalApplication);
      return opened ? UpdateStart.openedStore : UpdateStart.nothing;
    } on Exception {
      return UpdateStart.nothing;
    }
  }

  @override
  Future<void> openInstallPermission() async {}

  @override
  Future<void> requestNotifications() async {}
}
