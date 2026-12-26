import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/calendar/date_text.dart';
import '../../../core/di/app_services.dart';
import '../domain/app_updater.dart';

/// Einstellungen → App-Update (docs/UPDATES.md).
///
/// Installierte und neueste Version, „Jetzt prüfen", die tägliche Prüfung
/// an oder aus und – wenn es etwas Neues gibt – „Herunterladen und
/// installieren" mit Fortschritt. Das Update läuft im System weiter, auch
/// wenn die App geschlossen wird. Kommt die App aus einem Store, führt der
/// Knopf dorthin.
class AppUpdatePage extends StatefulWidget {
  const AppUpdatePage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const AppUpdatePage()));

  @override
  State<AppUpdatePage> createState() => _AppUpdatePageState();
}

class _AppUpdatePageState extends State<AppUpdatePage>
    with WidgetsBindingObserver {
  static const _playStoreUrl =
      'https://play.google.com/store/apps/details?id=will.neurohelp.help';

  late AppServices _services;
  bool _started = false;
  UpdateInfo? _info;
  bool _checking = false;

  /// Zwischen Antippen und Start: Der Knopf wartet auf die Fragen von
  /// Android und darf solange kein zweites Mal auslösen.
  bool _starting = false;
  String? _error;

  AppUpdater get _updater => _services.updater;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _services = AppScope.of(context);
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Zurück aus den Systemeinstellungen oder der Rückfrage von Android.
    if (state != AppLifecycleState.resumed) return;
    unawaited(_updater.refreshInstall());
    unawaited(_refresh());
  }

  Future<void> _load() async {
    // Läuft schon ein Update, vielleicht seit die App zu war?
    unawaited(_updater.refreshInstall());
    await _refresh();
    // Aus dem Play Store: GitHub nur auf ausdrücklichen Wunsch fragen.
    if (mounted && _info?.source != UpdateSource.playStore) await _check();
  }

  Future<void> _refresh() async {
    final info = await _updater.info();
    if (mounted) setState(() => _info = info);
  }

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final info = await _updater.check();
      if (mounted) setState(() => _info = info);
    } on UpdateException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _setAutoCheck(bool enabled) async {
    await _services.settings.setUpdateCheck(enabled: enabled);
    await _updater.setAutoCheck(enabled: enabled);
    // Ohne die Erlaubnis kann bei geschlossener App nichts erinnern.
    if (enabled) await _updater.requestNotifications();
    await _refresh();
  }

  Future<void> _install() async {
    setState(() => _starting = true);
    try {
      // Damit Android Bescheid geben kann, falls die App inzwischen zu ist.
      await _updater.requestNotifications();
      if (!mounted || !await _ensureInstallAllowed()) return;
      await _updater.start();
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  /// „Unbekannte Apps installieren" muss einmal erlaubt sein.
  Future<bool> _ensureInstallAllowed() async {
    await _refresh();
    if (!mounted) return false;
    if (_info?.installAllowed ?? false) return true;

    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Installieren erlauben'),
        content: const Text(
          'Android lässt Neurohelp noch keine Updates installieren. Schalte '
          'in den Einstellungen „Aus dieser Quelle zulassen" ein und komm '
          'dann zurück. Das Update startet danach von selbst.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            key: const Key('update_open_install_settings'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Einstellungen öffnen'),
          ),
        ],
      ),
    );
    if (open != true || !mounted) return false;

    final back = _waitForReturn();
    await _updater.openInstallSettings();
    await back;
    await _refresh();
    if (!mounted) return false;
    if (_info?.installAllowed ?? false) return true;
    _say('Noch nicht erlaubt. Ohne die Freigabe geht das Update nicht.');
    return false;
  }

  /// Wartet, bis der User aus den Systemeinstellungen zurück ist.
  Future<void> _waitForReturn() {
    final back = Completer<void>();
    var left = false;
    final listener = AppLifecycleListener(
      onHide: () => left = true,
      onResume: () {
        if (left && !back.isCompleted) back.complete();
      },
    );
    return back.future
        .timeout(const Duration(minutes: 5), onTimeout: () {})
        .whenComplete(listener.dispose);
  }

  Future<void> _openUrl(String url) async {
    // Nur https: Die Adresse stammt teils aus einer Antwort aus dem Netz.
    final uri = Uri.tryParse(url);
    var opened = false;
    if (uri != null && uri.scheme == 'https') {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } on Exception {
        opened = false;
      }
    }
    if (!opened && mounted) _say('Die Seite ließ sich nicht öffnen.');
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
  );

  static String _megabytes(int bytes) {
    final value = bytes / (1024 * 1024);
    return '${value.toStringAsFixed(value >= 10 ? 0 : 1).replaceAll('.', ',')}'
        ' MB';
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      appBar: AppBar(
        title: const Text('App-Update'),
        actions: [
          IconButton(
            key: const Key('update_check'),
            tooltip: 'Jetzt prüfen',
            onPressed: _checking ? null : _check,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: info == null
            ? const SizedBox.shrink()
            : ValueListenableBuilder<InstallStatus>(
                valueListenable: _updater.install,
                builder: (context, status, _) => ListView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                  children: _content(context, info, status),
                ),
              ),
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    UpdateInfo info,
    InstallStatus status,
  ) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final latest = info.latest;
    final dates = [
      if (info.lastCheck != null)
        'Zuletzt geprüft: ${DateText.dateTime(info.lastCheck!)}',
      if (latest?.published != null)
        'Erschienen: ${DateText.date(latest!.published!)}',
    ].join(' · ');

    return [
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _VersionTile(
                key: const Key('update_installed'),
                icon: Icons.phone_android_outlined,
                label: 'Installiert',
                value: info.installed,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _VersionTile(
                key: const Key('update_latest'),
                icon: Icons.cloud_download_outlined,
                label: 'Neueste',
                value: latest?.version ?? '–',
                highlight: info.isNewer,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      if (_checking)
        const LinearProgressIndicator()
      else if (_error != null)
        Text(_error!, key: const Key('update_error'))
      else if (info.lastCheck != null)
        Text(
          info.isNewer
              ? 'Es gibt eine neue Version.'
              : 'Du hast die neueste Version.',
          key: const Key('update_state'),
          style: theme.textTheme.titleMedium,
        ),
      if (dates.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(dates, style: muted),
      ],
      if (info.isNewer && latest != null) ...[
        const SizedBox(height: 16),
        _action(info, latest, status),
      ],
      ..._progress(muted, status),
      if (info.isNewer && info.canSelfInstall) ...[
        const SizedBox(height: 8),
        Text(
          'Die Datei kommt direkt aus dem Release auf GitHub und wird vor '
          'dem Einspielen geprüft. Deine Einträge bleiben erhalten.',
          style: muted,
        ),
      ],
      const SizedBox(height: 16),
      ..._autoCheck(info),
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.inventory_2_outlined),
        title: const Text('Installiert über'),
        subtitle: Text(switch (info.source) {
          UpdateSource.playStore => 'Google Play',
          UpdateSource.appStore => 'App Store',
          UpdateSource.github =>
            info.canSelfInstall ? 'APK von GitHub' : 'Direkt installiert',
        }),
      ),
      if (latest != null && latest.notes.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(
          'Neu in Version ${latest.version}',
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        SelectableText(
          latest.notes,
          key: const Key('update_notes'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      if (latest != null && info.source != UpdateSource.appStore)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('update_release_page'),
            onPressed: () => _openUrl(latest.pageUrl),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: const Text('Release auf GitHub'),
          ),
        ),
    ];
  }

  Widget _action(UpdateInfo info, AppRelease latest, InstallStatus status) {
    if (!info.canSelfInstall) {
      final (label, url) = switch (info.source) {
        UpdateSource.playStore => (
          'Im Play Store aktualisieren',
          _playStoreUrl,
        ),
        UpdateSource.appStore => ('Im App Store aktualisieren', latest.pageUrl),
        UpdateSource.github => ('Auf GitHub ansehen', latest.pageUrl),
      };
      return FilledButton.icon(
        key: const Key('update_open_store'),
        onPressed: () => _openUrl(url),
        icon: const Icon(Icons.open_in_new),
        label: Text(label),
      );
    }
    if (status.state == InstallState.downloading) {
      return OutlinedButton.icon(
        key: const Key('update_cancel'),
        onPressed: _updater.cancel,
        icon: const Icon(Icons.close),
        label: const Text('Download abbrechen'),
      );
    }
    final size = latest.sizeBytes;
    final again =
        status.state == InstallState.failed ||
        status.state == InstallState.confirm;
    return FilledButton.icon(
      key: const Key('update_install'),
      onPressed: status.isBusy || _starting ? null : _install,
      icon: const Icon(Icons.system_update_outlined),
      label: Text(
        '${again ? 'Erneut versuchen' : 'Herunterladen und installieren'}'
        '${size == null ? '' : ' (${_megabytes(size)})'}',
      ),
    );
  }

  List<Widget> _progress(TextStyle? muted, InstallStatus status) {
    final text = switch (status.state) {
      InstallState.idle => null,
      InstallState.downloading when status.waiting =>
        'Wartet auf eine Verbindung. Android macht dann von selbst weiter.',
      InstallState.downloading =>
        'Lädt … ${_megabytes(status.received)}'
            '${status.total > 0 ? ' von ${_megabytes(status.total)}' : ''}',
      InstallState.installing =>
        'Wird geprüft und eingespielt. Neurohelp geht dabei kurz zu, eine '
            'Benachrichtigung sagt Bescheid, wenn es fertig ist.',
      InstallState.confirm =>
        'Android fragt jetzt nach. Tippe dort auf „Aktualisieren". Kommt '
            'keine Rückfrage, tippe auf „Erneut versuchen".',
      InstallState.done => 'Das Update ist installiert.',
      InstallState.failed => status.message ?? 'Das hat nicht geklappt.',
    };
    if (text == null) return const [];
    return [
      const SizedBox(height: 12),
      if (status.state == InstallState.downloading) ...[
        LinearProgressIndicator(value: status.progress ?? 0),
        const SizedBox(height: 8),
      ],
      Text(text, key: const Key('update_progress')),
      if (status.state == InstallState.downloading)
        Text(
          'Du kannst die App ruhig zumachen. Das Update läuft weiter und wird '
          'danach eingespielt.',
          style: muted,
        ),
    ];
  }

  List<Widget> _autoCheck(UpdateInfo info) {
    final fromPlay = info.source == UpdateSource.playStore;
    final enabled = _services.settings.current.updateCheck && !fromPlay;
    return [
      SwitchListTile(
        key: const Key('update_auto_check'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Täglich automatisch prüfen'),
        subtitle: Text(switch (info.source) {
          UpdateSource.playStore => 'Deine Updates kommen über Google Play.',
          UpdateSource.appStore =>
            'Einmal am Tag beim Öffnen der App. Installiert wird im App '
                'Store.',
          UpdateSource.github =>
            'Solange ein Update offen ist, erinnert dich einmal am Tag eine '
                'Benachrichtigung, bei geschlossener App nur zwischen 8 und '
                '21 Uhr.',
        }),
        value: enabled,
        onChanged: fromPlay ? null : _setAutoCheck,
      ),
      if (enabled && info.canSelfInstall && !info.notificationsAllowed)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('update_allow_notifications'),
            onPressed: _updater.openNotificationSettings,
            child: const Text('Benachrichtigungen dafür erlauben'),
          ),
        ),
    ];
  }
}

class _VersionTile extends StatelessWidget {
  const _VersionTile({
    required this.icon,
    required this.label,
    required this.value,
    this.highlight = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = highlight ? scheme.onPrimaryContainer : scheme.onSurface;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: highlight
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 8),
          Text(label, style: theme.textTheme.bodySmall?.copyWith(color: color)),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
