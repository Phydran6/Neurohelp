import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/capture.dart';

/// Der Weg zurück in die App, aus der eine Aufgabe kam.
///
/// Führt direkt zur Nachricht, solange Android den Sprung noch kennt, sonst
/// in die App. Auf dem Knopf steht deshalb nur der Name der App – mehr lässt
/// sich vorher nicht sicher versprechen.
class OpenSourceAppButton extends StatelessWidget {
  const OpenSourceAppButton({required this.source, super.key});

  final CaptureSource source;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await AppScope.of(context).captureInbox.openSource(source);
    if (opened || !messenger.mounted) return;

    messenger.showSnackBar(
      SnackBar(
        content: Text('${source.app.label} lässt sich gerade nicht öffnen.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('open_source_app'),
    onPressed: () => _open(context),
    icon: const Icon(Icons.open_in_new, size: 20),
    label: Text('${source.app.label} öffnen'),
  );
}
