import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/capture.dart';

/// Der Weg zurück in die App, aus der eine Aufgabe kam.
///
/// Öffnet die App, nicht die einzelne Nachricht: Die Benachrichtigung, die
/// dorthin führen würde, ist meistens schon weg.
class OpenSourceAppButton extends StatelessWidget {
  const OpenSourceAppButton({required this.app, super.key});

  final CaptureApp app;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final opened = await AppScope.of(context).captureInbox.openApp(app);
    if (opened || !messenger.mounted) return;

    messenger.showSnackBar(
      SnackBar(
        content: Text('${app.label} lässt sich gerade nicht öffnen.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    key: const Key('open_source_app'),
    onPressed: () => _open(context),
    icon: const Icon(Icons.open_in_new, size: 20),
    label: Text('${app.label} öffnen'),
  );
}
