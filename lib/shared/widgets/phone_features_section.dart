import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/companion/companion_style.dart';
import '../../core/di/app_services.dart';
import '../../features/calls/presentation/companion_choice.dart';
import '../../features/capture/domain/capture.dart';
import '../../features/capture/presentation/capture_settings_page.dart';

/// „Am Telefon" in den Einstellungen: Anrufbegleitung und Aufgaben aus
/// anderen Apps. Beides gibt es nur auf Android – auf dem iPhone bleibt der
/// Abschnitt unsichtbar.
class PhoneFeaturesSection extends StatefulWidget {
  const PhoneFeaturesSection({super.key});

  @override
  State<PhoneFeaturesSection> createState() => _PhoneFeaturesSectionState();
}

class _PhoneFeaturesSectionState extends State<PhoneFeaturesSection> {
  CaptureStatus _capture = CaptureStatus.unsupported;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) unawaited(_load());
  }

  Future<void> _load() async {
    final status = await AppScope.of(context).capture.status();
    if (!mounted) return;
    setState(() {
      _capture = status;
      _loaded = true;
    });
  }

  Future<void> _chooseCompanion() async {
    final services = AppScope.of(context);
    final chosen = await askCompanionStyle(context);
    if (chosen == null) return;
    await services.settings.setCompanionStyle(chosen);
    if (chosen == CompanionStyle.overlay &&
        !await services.companion.isPermissionGranted) {
      await services.companion.requestPermission();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.of(context);
    final hasCompanion = services.companion.availableStyles.isNotEmpty;
    if (!hasCompanion && !_capture.supported) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final style = services.settings.current.companionStyle;

    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        key: const Key('phone_section'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Am Telefon', style: theme.textTheme.titleMedium),
          if (hasCompanion)
            ListTile(
              key: const Key('settings_companion'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.picture_in_picture_alt_outlined),
              title: const Text('Stichpunkte beim Anrufen'),
              subtitle: Text(switch (style) {
                CompanionStyle.overlay => 'Als kleines Fenster über dem Anruf',
                CompanionStyle.splitScreen => 'Hier in der App',
                _ => 'Noch nicht gewählt – kommt beim ersten Anruf',
              }),
              onTap: _chooseCompanion,
            ),
          if (_capture.supported)
            ListTile(
              key: const Key('settings_capture'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.move_to_inbox_outlined),
              title: const Text('Aufgaben aus anderen Apps'),
              subtitle: Text(
                _capture.isActive
                    ? 'An – aus den Apps, die du ausgewählt hast'
                    : 'Aus Mails, WhatsApp & Co. Aufgaben machen',
              ),
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const CaptureSettingsPage(),
                  ),
                );
                if (mounted) unawaited(_load());
              },
            ),
        ],
      ),
    );
  }
}
