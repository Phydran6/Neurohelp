import 'package:flutter/material.dart';

import '../../../core/companion/companion_style.dart';
import '../../../core/di/app_services.dart';

/// Die einmalige Wahl der Anrufbegleitung (Konzept, Abschnitt 8a).
///
/// Kommt beim ersten Anruf und steht danach in den Einstellungen. Auf iOS
/// und in Tests gibt es nichts zu wählen – dann kommt die Frage nie.
Future<CompanionStyle?> askCompanionStyle(BuildContext context) {
  final styles = AppScope.of(context).companion.availableStyles;
  if (styles.isEmpty) return Future.value();

  return showModalBottomSheet<CompanionStyle>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Wo sollen die Stichpunkte stehen, während du telefonierst?',
              style: Theme.of(sheetContext).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Fragt nur dieses eine Mal. Ändern geht in den Einstellungen.',
              style: Theme.of(sheetContext).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            if (styles.contains(CompanionStyle.overlay))
              FilledButton(
                key: const Key('companion_overlay'),
                onPressed: () =>
                    Navigator.of(sheetContext).pop(CompanionStyle.overlay),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Als kleines Fenster über dem Anruf'),
                ),
              ),
            const SizedBox(height: 8),
            if (styles.contains(CompanionStyle.splitScreen))
              OutlinedButton(
                key: const Key('companion_screen'),
                onPressed: () =>
                    Navigator.of(sheetContext).pop(CompanionStyle.splitScreen),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Hier in der App – ich wechsle selbst hin'),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Sorgt dafür, dass das Fenster erscheinen darf.
///
/// Fragt beim ersten Mal nach der Darstellung und schickt bei Bedarf in die
/// Systemeinstellung „Über anderen Apps einblenden". Liefert die gültige
/// Darstellung – oder [CompanionStyle.none], wenn es ohne Fenster weitergeht.
/// Nie eine Sackgasse: Ohne Fenster stehen die Stichpunkte in der App.
Future<CompanionStyle> ensureCompanion(BuildContext context) async {
  final services = AppScope.of(context);
  final companion = services.companion;
  if (companion.availableStyles.isEmpty) return CompanionStyle.none;

  var style = services.settings.current.companionStyle;
  if (style == CompanionStyle.none) {
    final chosen = await askCompanionStyle(context);
    if (chosen == null) return CompanionStyle.none;
    await services.settings.setCompanionStyle(chosen);
    style = chosen;
  }

  if (style != CompanionStyle.overlay) return style;
  if (await companion.isPermissionGranted) return style;
  if (!context.mounted) return CompanionStyle.none;

  final go = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Einmal erlauben'),
      content: const Text(
        'Damit das Fenster über dem Anruf erscheinen darf, braucht '
        'Neurohelp die Erlaubnis „Über anderen Apps einblenden". Gleich '
        'öffnet sich die Einstellung – Schalter an, dann zurück.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Diesmal ohne'),
        ),
        FilledButton(
          key: const Key('companion_permission_go'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Einstellung öffnen'),
        ),
      ],
    ),
  );
  if (go == true) await companion.requestPermission();
  // Ob es geklappt hat, zeigt sich, wenn das Fenster gebraucht wird – beim
  // Wechsel zur Telefon-App wird erneut geprüft.
  return style;
}
