import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/update_status.dart';
import 'update_actions.dart';

/// „Updates" in den Einstellungen.
///
/// Android-APK von GitHub: automatisch, nur Bescheid sagen oder aus.
/// iPhone: ein Satz, dass der App Store das übernimmt, und ein Knopf
/// zum Nachsehen. Play-Version und Tests: unsichtbar – dort gibt es nichts
/// einzustellen.
class UpdateSettingsSection extends StatefulWidget {
  const UpdateSettingsSection({super.key});

  @override
  State<UpdateSettingsSection> createState() => _UpdateSettingsSectionState();
}

class _UpdateSettingsSectionState extends State<UpdateSettingsSection>
    with WidgetsBindingObserver {
  UpdateStatus _status = UpdateStatus.unsupported;
  bool _started = false;
  bool _checking = false;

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
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh({bool check = false}) async {
    final updater = AppScope.of(context).updater;
    if (check) setState(() => _checking = true);
    final status = check ? await updater.check() : await updater.status();
    if (!mounted) return;
    setState(() {
      _status = status;
      _checking = false;
    });
  }

  Future<void> _setMode(UpdateMode mode) async {
    final services = AppScope.of(context);
    await services.settings.setUpdateMode(mode);
    await services.updater.configure(mode);
    if (mode == UpdateMode.auto || mode == UpdateMode.manual) {
      await services.updater.requestNotifications();
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (!s.supported) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final mode = AppScope.of(context).settings.current.updateMode;

    // Der Abstand zum nächsten Abschnitt gehört hierher: Ist der Abschnitt
    // unsichtbar, soll auch keine Lücke bleiben.
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        key: const Key('update_section'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Updates', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            s.hasUpdate
                ? 'Du hast ${s.current}. Neu ist ${s.available}.'
                : 'Du hast ${s.current.isEmpty ? 'die neueste' : s.current} – '
                      'das ist die neueste Version.',
            key: const Key('update_version_text'),
            style: muted,
          ),
          if (s.storeName != null) ...[
            const SizedBox(height: 8),
            Text(
              'Auf dem iPhone kommen neue Versionen über den ${s.storeName}. '
              'Ist dort „App-Updates" an (iPhone-Einstellungen → App Store), '
              'passiert das ganz von allein.',
              style: muted,
            ),
          ],
          if (s.canChooseMode) ...[
            const SizedBox(height: 12),
            RadioGroup<UpdateMode>(
              groupValue: mode,
              onChanged: (value) {
                if (value != null) unawaited(_setMode(value));
              },
              child: const Column(
                children: [
                  RadioListTile<UpdateMode>(
                    key: Key('update_mode_auto'),
                    value: UpdateMode.auto,
                    title: Text('Automatisch'),
                    subtitle: Text(
                      'Lädt im WLAN und spielt das Update ein, auch wenn die '
                      'App zu ist. Danach eine leise Nachricht.',
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  RadioListTile<UpdateMode>(
                    key: Key('update_mode_manual'),
                    value: UpdateMode.manual,
                    title: Text('Nur Bescheid sagen'),
                    subtitle: Text(
                      'Du entscheidest selbst, wann aktualisiert wird.',
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  RadioListTile<UpdateMode>(
                    key: Key('update_mode_off'),
                    value: UpdateMode.off,
                    title: Text('Gar nicht nachsehen'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
            if (mode == UpdateMode.auto && !s.canInstallPackages) ...[
              const SizedBox(height: 4),
              Text(
                'Damit das ohne Nachfrage klappt, muss Neurohelp einmal Apps '
                'installieren dürfen. Das ist nur für die eigenen Updates.',
                style: muted,
              ),
              TextButton(
                key: const Key('update_allow_install'),
                onPressed: () =>
                    AppScope.of(context).updater.openInstallPermission(),
                child: const Text('Erlauben'),
              ),
            ],
          ],
          if (s.state == UpdateState.failed && s.error != null) ...[
            const SizedBox(height: 8),
            Text(s.error!, style: muted),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              if (s.hasUpdate && !s.isBusy)
                FilledButton.tonal(
                  key: const Key('update_install'),
                  onPressed: () async {
                    await startUpdate(context, s);
                    if (mounted) await _refresh();
                  },
                  child: Text(
                    s.storeName != null
                        ? 'Zum ${s.storeName}'
                        : 'Jetzt aktualisieren',
                  ),
                ),
              TextButton(
                key: const Key('update_check'),
                onPressed: _checking ? null : () => _refresh(check: true),
                child: Text(_checking ? 'Schaue nach …' : 'Jetzt nachsehen'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
