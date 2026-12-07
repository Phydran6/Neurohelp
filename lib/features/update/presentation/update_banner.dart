import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/update_status.dart';
import 'update_actions.dart';

/// Ein ruhiger Hinweis im Hauptmenü, wenn eine neue Version da ist.
///
/// Kein Pop-up, kein roter Punkt, keine Wiederholung: eine Karte, die man
/// übersehen darf. Im Automatik-Modus erscheint sie nur, wenn die App doch
/// eine Entscheidung braucht – etwa weil Android einmal nachfragen will.
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key});

  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner>
    with WidgetsBindingObserver {
  UpdateStatus _status = UpdateStatus.unsupported;
  bool _started = false;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      unawaited(_refresh(check: true));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Zurück aus den Systemeinstellungen oder aus dem Installationsdialog.
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh({bool check = false}) async {
    final updater = AppScope.of(context).updater;
    final status = check ? await updater.check() : await updater.status();
    if (!mounted) return;
    setState(() => _status = status);

    // Während geladen wird, alle paar Sekunden nachsehen. Danach nicht mehr.
    _poll?.cancel();
    if (status.isBusy) {
      _poll = Timer(const Duration(seconds: 2), () => unawaited(_refresh()));
    }
  }

  bool get _visible {
    final s = _status;
    if (!s.supported) return false;
    if (s.state == UpdateState.failed ||
        s.state == UpdateState.waitingForUser) {
      return true;
    }
    if (!s.hasUpdate) return false;
    // Automatisch: läuft von allein, kein Hinweis nötig – außer es läuft
    // gerade sichtbar etwas.
    if (s.canChooseMode && s.mode == UpdateMode.auto) return s.isBusy;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final s = _status;
    final text = switch (s.state) {
      UpdateState.downloading =>
        'Neurohelp ${s.available ?? ''} wird geladen'
            '${s.progress == null ? ' …' : ' – ${(s.progress! * 100).round()} %'}',
      UpdateState.installing => 'Update wird eingespielt …',
      UpdateState.waitingForUser =>
        'Das Update ist fertig geladen. Android will einmal bestätigt haben.',
      UpdateState.failed => s.error ?? 'Das Update hat nicht geklappt.',
      UpdateState.idle =>
        'Neurohelp ${s.available} ist da. Wenn du magst – keine Eile.',
    };

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        key: const Key('update_banner'),
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(
              Icons.system_update_outlined,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                ),
              ),
            ),
            if (!s.isBusy)
              TextButton(
                key: const Key('update_banner_install'),
                onPressed: () async {
                  await startUpdate(context, s);
                  if (mounted) await _refresh();
                },
                child: Text(
                  s.storeName != null
                      ? 'Zum ${s.storeName}'
                      : (s.state == UpdateState.failed
                            ? 'Nochmal'
                            : 'Aktualisieren'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
