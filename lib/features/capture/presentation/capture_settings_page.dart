import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/capture.dart';

/// „Aufgaben aus anderen Apps": Hauptschalter, Zugriff, und je App, was mit
/// ihren Benachrichtigungen passiert.
///
/// Standard ist für jede App „nicht lesen". Der User wählt aus – es wird
/// nie mehr gelesen, als er ausdrücklich angeschaltet hat.
class CaptureSettingsPage extends StatefulWidget {
  const CaptureSettingsPage({super.key});

  @override
  State<CaptureSettingsPage> createState() => _CaptureSettingsPageState();
}

class _CaptureSettingsPageState extends State<CaptureSettingsPage>
    with WidgetsBindingObserver {
  CaptureStatus _status = CaptureStatus.unsupported;
  List<CaptureApp> _apps = const [];
  bool _loading = true;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Zurück aus den Systemeinstellungen: Zugriff neu prüfen.
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final capture = AppScope.of(context).capture;
    final status = await capture.status();
    final apps = status.supported ? await capture.apps() : const <CaptureApp>[];
    if (!mounted) return;
    setState(() {
      _status = status;
      _apps = apps;
      _loading = false;
    });
  }

  Future<void> _setEnabled(bool enabled) async {
    final capture = AppScope.of(context).capture;
    await capture.setEnabled(enabled: enabled);
    if (enabled && !_status.accessGranted) await capture.openAccessSettings();
    await _load();
  }

  Future<void> _setMode(CaptureApp app, CaptureMode mode) async {
    await AppScope.of(context).capture.setMode(app.packageName, mode);
    if (!mounted) return;
    setState(() {
      _apps = [
        for (final a in _apps)
          a.packageName == app.packageName ? a.copyWith(mode: mode) : a,
      ];
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final filter = _filter.toLowerCase();
    final visible = [
      for (final app in _apps)
        if (filter.isEmpty || app.label.toLowerCase().contains(filter)) app,
    ];
    final chosen = _apps.where((a) => a.mode != CaptureMode.off).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Aufgaben aus anderen Apps')),
      body: SafeArea(
        child: _loading
            ? const SizedBox.shrink()
            : !_status.supported
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Das geht nur auf Android. Auf dem iPhone darf keine App '
                  'die Nachrichten anderer Apps lesen.',
                  style: muted,
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                children: [
                  Text(
                    'Neurohelp kann die Benachrichtigungen von Apps lesen, die '
                    'du auswählst – deine Mails, WhatsApp, was du willst. '
                    'Daraus werden Vorschläge in „Aufgabe sortieren", oder '
                    'gleich eine Aufgabe.\n\n'
                    'Alles bleibt auf deinem Telefon. Es geht nichts an einen '
                    'Server, auch nicht an die KI.',
                    style: muted,
                  ),
                  const SizedBox(height: 16),
                  SwitchListTile(
                    key: const Key('capture_enabled'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Benachrichtigungen lesen'),
                    subtitle: Text(
                      _status.enabled
                          ? (_status.accessGranted
                                ? 'Läuft – auch wenn Neurohelp zu ist.'
                                : 'Android muss es noch erlauben.')
                          : 'Aus. Es wird nichts gelesen.',
                    ),
                    value: _status.enabled,
                    onChanged: (value) => unawaited(_setEnabled(value)),
                  ),
                  if (_status.enabled && !_status.accessGranted) ...[
                    Text(
                      'Tipp in der Liste, die gleich aufgeht, auf Neurohelp und '
                      'erlaube den Zugriff. Danach hierher zurück.',
                      style: muted,
                    ),
                    TextButton(
                      key: const Key('capture_open_access'),
                      onPressed: () =>
                          AppScope.of(context).capture.openAccessSettings(),
                      child: const Text('Zugriff erlauben'),
                    ),
                  ],
                  if (_status.enabled) ...[
                    const SizedBox(height: 16),
                    Text(
                      chosen == 0
                          ? 'Welche Apps? Noch keine ausgewählt.'
                          : 'Welche Apps? $chosen ausgewählt.',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Oben stehen die, die dir zuletzt etwas geschickt haben.',
                      style: muted,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('capture_filter'),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'App suchen',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (value) => setState(() => _filter = value),
                    ),
                    const SizedBox(height: 8),
                    for (final app in visible)
                      _AppRow(
                        key: Key('capture_app_${app.packageName}'),
                        app: app,
                        onChanged: (mode) => unawaited(_setMode(app, mode)),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  const _AppRow({required this.app, required this.onChanged, super.key});

  final CaptureApp app;
  final ValueChanged<CaptureMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(app.label),
      subtitle: Text(switch (app.mode) {
        CaptureMode.off => 'Wird nicht gelesen',
        CaptureMode.suggest => 'Als Vorschlag',
        CaptureMode.task => 'Jede Nachricht wird eine Aufgabe',
      }),
      trailing: PopupMenuButton<CaptureMode>(
        tooltip: 'Was passieren soll',
        initialValue: app.mode,
        onSelected: onChanged,
        itemBuilder: (_) => const [
          PopupMenuItem(value: CaptureMode.off, child: Text('Nicht lesen')),
          PopupMenuItem(
            value: CaptureMode.suggest,
            child: Text('Als Vorschlag'),
          ),
          PopupMenuItem(
            value: CaptureMode.task,
            child: Text('Gleich als Aufgabe'),
          ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            app.mode == CaptureMode.off
                ? Icons.notifications_off_outlined
                : Icons.notifications_active_outlined,
          ),
        ),
      ),
    );
  }
}
