import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/di/app_services.dart';
import '../../../core/security/screen_privacy.dart';
import '../../../core/settings/settings_controller.dart';
import 'lock_screen.dart';

/// Entscheidet, wann die App-Sperre davorliegt (Konzept, Abschnitt 13).
///
/// Beim Start – und wieder, wenn die App länger als [relockAfter] im
/// Hintergrund war. Kurz zur Mail-App, zum Telefon oder zur
/// Authenticator-App und zurück fragt nichts: Eine Hürde, nicht sieben.
///
/// Die Sperre legt sich **über** die laufende App, statt sie zu ersetzen. Wer
/// mitten in einer Nachricht war, findet sie danach genauso wieder.
///
/// Muss **über** der `MaterialApp` stehen: Nur dann erfährt sie vor dem
/// Navigator von der Zurück-Taste. Sonst würde „Zurück" hinter der Sperre
/// blättern.
class LockGate extends StatefulWidget {
  const LockGate({required this.builder, this.now = DateTime.now, super.key});

  /// Baut die App. Der übergebene Wert gehört in `MaterialApp.builder`.
  final Widget Function(BuildContext context, TransitionBuilder cover) builder;

  /// Die Uhr. Austauschbar, damit Tests nicht minutenlang warten.
  final DateTime Function() now;

  /// So lange darf die App weg sein, ohne dass neu gefragt wird.
  static const Duration relockAfter = Duration(minutes: 5);

  @override
  State<LockGate> createState() => _LockGateState();
}

class _LockGateState extends State<LockGate> with WidgetsBindingObserver {
  SettingsController? _settings;

  bool _unlocked = false;

  /// Vor dem ersten Entsperren wird dahinter gar nichts gebaut.
  bool _opened = false;

  /// Ob die App sich gerade für den App-Umschalter abdeckt (nur iOS).
  bool _covered = false;

  DateTime? _leftAt;
  bool? _hidden;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppScope.of(context).settings;
    if (identical(settings, _settings)) return;

    _settings?.removeListener(_onSettings);
    _settings = settings..addListener(_onSettings);
    if (settings.isLoaded) {
      _readSettings(settings);
    } else {
      unawaited(settings.load());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings?.removeListener(_onSettings);
    super.dispose();
  }

  /// Ob es überhaupt etwas zu sperren gibt. Während des Onboardings nicht:
  /// Die PIN steht da vielleicht schon, aber fertig ist noch nichts.
  bool get _hasLock {
    final settings = _settings!;
    return settings.isLoaded &&
        settings.current.onboardingCompleted &&
        settings.current.isLocked;
  }

  bool get _isLocked => _hasLock && !_unlocked;

  void _onSettings() {
    if (mounted) setState(() => _readSettings(_settings!));
  }

  void _readSettings(SettingsController settings) {
    if (!settings.isLoaded) return;

    // Ohne Sperre gilt die App als offen. Wer sie gerade erst einrichtet,
    // steht deshalb nicht im selben Moment davor.
    if (!_hasLock) _unlocked = true;
    if (_unlocked) _opened = true;

    if (_hidden != _hasLock) {
      _hidden = _hasLock;
      unawaited(ScreenPrivacy.hideFromRecents(hidden: _hasLock));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _return();
      case AppLifecycleState.inactive:
        _cover();
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _cover();
        _leftAt ??= widget.now();
      case AppLifecycleState.detached:
        break;
    }
  }

  void _cover() {
    // Auf Android heißt `inactive` auch: Benachrichtigungen heruntergezogen
    // oder im geteilten Bildschirm nebenan getippt. Da soll nichts
    // verschwinden; das Verdecken übernimmt [ScreenPrivacy].
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    if (!_hasLock || _covered) return;
    setState(() => _covered = true);
  }

  void _return() {
    final leftAt = _leftAt;
    _leftAt = null;

    var relock = false;
    if (leftAt != null && _hasLock && _unlocked) {
      final away = widget.now().difference(leftAt);
      // Negativ heißt: Die Uhr wurde zurückgestellt. Dann lieber fragen.
      relock = away.isNegative || away >= LockGate.relockAfter;
    }
    if (!relock && !_covered) return;

    setState(() {
      _covered = false;
      if (relock) _unlocked = false;
    });

    if (relock) {
      FocusManager.instance.primaryFocus?.unfocus();
      // Die Zurück-Geste erledigt jetzt das System: Sie verlässt die App,
      // statt dahinter eine Seite zu schließen.
      unawaited(SystemNavigator.setFrameworkHandlesBack(false));
    }
  }

  void _unlock() {
    setState(() {
      _unlocked = true;
      _opened = true;
    });
    unawaited(SystemNavigator.setFrameworkHandlesBack(true));
  }

  /// „Zurück" auf dem Sperrbildschirm verlässt die App.
  @override
  Future<bool> didPopRoute() async {
    if (!_isLocked) return false;
    await SystemNavigator.pop();
    return true;
  }

  Widget _wrap(BuildContext context, Widget? child) {
    if (!_settings!.isLoaded) return const SizedBox.shrink();
    final locked = _isLocked;

    return Stack(
      fit: StackFit.expand,
      children: [
        if (_opened)
          // Bleibt immer an derselben Stelle im Baum, sonst wäre der Stand
          // dahinter nach dem Entsperren weg.
          Offstage(
            key: const Key('lock_gate_content'),
            offstage: locked,
            child: TickerMode(
              enabled: !locked,
              child: ExcludeFocus(
                excluding: locked,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        if (locked)
          // Eigener Messenger: Eine Meldung von dahinter hat auf der Sperre
          // nichts verloren. Eigenes Overlay: Das Eingabefeld braucht eins,
          // und das des Navigators liegt darunter.
          ScaffoldMessenger(
            key: const Key('lock_gate_lock'),
            child: Overlay.wrap(
              child: FocusScope(child: LockScreen(onUnlocked: _unlock)),
            ),
          ),
        if (_covered && !locked)
          const PrivacyCover(key: Key('lock_gate_cover')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _wrap);
}

/// Was der App-Umschalter statt des Inhalts zeigt: nur den Namen.
class PrivacyCover extends StatelessWidget {
  const PrivacyCover({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      child: Center(
        child: Text(
          'Neurohelp',
          style: theme.textTheme.displaySmall?.copyWith(
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
