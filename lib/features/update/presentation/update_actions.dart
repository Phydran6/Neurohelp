import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/update_status.dart';

/// „Jetzt aktualisieren" – mit einem Satz dazu, was gerade passiert.
///
/// Geteilt von Hinweis im Menü und Einstellungen, damit beide dasselbe
/// sagen.
Future<void> startUpdate(BuildContext context, UpdateStatus status) async {
  final services = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);

  // Ohne Erlaubnis für Benachrichtigungen kann Android nach dem Laden nicht
  // Bescheid geben, wenn die App gerade nicht offen ist.
  await services.updater.requestNotifications();
  final result = await services.updater.install();

  final message = switch (result) {
    UpdateStart.started =>
      'Lädt im Hintergrund. Du kannst die App ruhig zumachen – '
          'falls Android am Ende nachfragen will, sagt es Bescheid.',
    UpdateStart.needsPermission =>
      'Erlaub Neurohelp einmal, Apps zu installieren – dann geht es von '
          'selbst weiter. Danach hier nochmal antippen.',
    UpdateStart.openedStore => null,
    UpdateStart.nothing =>
      'Gerade gibt es nichts zu aktualisieren, oder es ging nicht. '
          'Später nochmal probieren.',
  };
  if (message == null) return;
  messenger.showSnackBar(
    SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
  );
}
