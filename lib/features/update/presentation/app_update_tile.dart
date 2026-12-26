import 'package:flutter/material.dart';

import '../../../core/config/app_version.dart';
import '../../../core/di/app_services.dart';
import '../domain/app_updater.dart';
import 'app_update_page.dart';

/// „App-Update" in den Einstellungen – mit einem Punkt, wenn es etwas Neues
/// gibt.
class AppUpdateTile extends StatelessWidget {
  const AppUpdateTile({super.key});

  @override
  Widget build(BuildContext context) {
    final updater = AppScope.of(context).updater;
    if (!updater.isAvailable) return const SizedBox.shrink();

    return ValueListenableBuilder<AppRelease?>(
      valueListenable: updater.available,
      builder: (context, update, _) => Padding(
        // Der Abstand gehört hierher: Fehlt die Kachel, soll auch keine
        // Lücke bleiben.
        padding: const EdgeInsets.only(bottom: 32),
        child: ListTile(
          key: const Key('settings_app_update'),
          contentPadding: EdgeInsets.zero,
          leading: UpdateDot(
            visible: update != null,
            child: const Icon(Icons.system_update_outlined),
          ),
          title: const Text('App-Update'),
          subtitle: Text(
            update == null
                ? 'Version ${AppVersion.label} · nach Updates suchen'
                : 'Neue Version ${update.version} – jetzt installieren',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => AppUpdatePage.open(context),
        ),
      ),
    );
  }
}

/// Der Punkt für „es gibt eine neue Version". In der Farbe der App statt in
/// Rot: Es ist ein Hinweis, kein Alarm.
class UpdateDot extends StatelessWidget {
  const UpdateDot({required this.visible, required this.child, super.key});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => Badge(
    isLabelVisible: visible,
    backgroundColor: Theme.of(context).colorScheme.primary,
    child: child,
  );
}
