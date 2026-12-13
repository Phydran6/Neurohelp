import 'package:flutter/material.dart';

import '../../core/files/file_saver.dart';
import '../../core/logging/app_logger.dart';
import '../../core/logging/diagnostics_log.dart';

/// „Fehlerprotokoll weitergeben“ – im Hilfe-Bereich und auf dem
/// Fehlerbildschirm beim Start (docs/DIAGNOSE.md).
///
/// Ohne Protokoll auf der Plattform (iOS) unsichtbar.
class DiagnosticsExport extends StatefulWidget {
  const DiagnosticsExport({
    required this.log,
    required this.files,
    this.showClear = true,
    super.key,
  });

  final DiagnosticsLog log;
  final FileSaver files;

  /// Auf dem Fehlerbildschirm nicht: Dort wird gesucht, nicht aufgeräumt.
  final bool showClear;

  @override
  State<DiagnosticsExport> createState() => _DiagnosticsExportState();
}

class _DiagnosticsExportState extends State<DiagnosticsExport> {
  String? _folder;

  @override
  void initState() {
    super.initState();
    if (widget.log.isAvailable) _loadFolder();
  }

  Future<void> _loadFolder() async {
    final folder = await widget.log.location();
    if (mounted) setState(() => _folder = folder);
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    final content = await widget.log.read();
    if (content.trim().isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Das Protokoll ist leer.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      await widget.files.save(
        fileName: diagnosticsFileName(DateTime.now()),
        content: content,
        subject: 'Neurohelp – Fehlerprotokoll',
      );
    } on Exception catch (error, stackTrace) {
      AppLogger.error(
        'Fehlerprotokoll ließ sich nicht weitergeben',
        scope: 'diagnostics',
        error: error,
        stackTrace: stackTrace,
      );
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Das Teilen hat gerade nicht geklappt.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _clear() async {
    final messenger = ScaffoldMessenger.of(context);
    await widget.log.clear();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Protokoll geleert.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.log.isAvailable) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Column(
      key: const Key('diagnostics_export'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Fehlerprotokoll', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          'Neurohelp schreibt mit, was technisch passiert: Startschritte, '
          'Fehler, Abstürze. Keine Inhalte aus deinen Aufgaben oder '
          'Nachrichten. Das Protokoll bleibt auf dem Gerät, bis du es selbst '
          'weitergibst.',
          style: muted,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('diagnostics_share'),
              onPressed: _share,
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Protokoll teilen'),
            ),
            if (widget.showClear)
              TextButton(
                key: const Key('diagnostics_clear'),
                onPressed: _clear,
                child: const Text('Leeren'),
              ),
          ],
        ),
        if (_folder != null) ...[
          const SizedBox(height: 12),
          Text('Liegt außerdem im Gerätespeicher:', style: muted),
          const SizedBox(height: 4),
          SelectableText(
            _folder!,
            key: const Key('diagnostics_folder'),
            style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
        ],
      ],
    );
  }
}

/// `neurohelp-protokoll-2026-12-12-2105.txt` – sortiert sich nach Datum.
String diagnosticsFileName(DateTime at) {
  String two(int value) => value.toString().padLeft(2, '0');
  return 'neurohelp-protokoll-${at.year}-${two(at.month)}-${two(at.day)}-'
      '${two(at.hour)}${two(at.minute)}.txt';
}
