import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/di/app_services.dart';
import '../domain/app_updater.dart';
import 'app_update_page.dart';

/// Liegt um die Startseite: sieht beim Öffnen der App nach einer neuen
/// Version und bringt den User nach einem Tippen auf die Benachrichtigung
/// zur Seite „App-Update".
class UpdateWatch extends StatefulWidget {
  const UpdateWatch({required this.child, super.key});

  final Widget child;

  @override
  State<UpdateWatch> createState() => _UpdateWatchState();
}

class _UpdateWatchState extends State<UpdateWatch> with WidgetsBindingObserver {
  AppUpdater? _updater;
  bool _pageOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_updater != null) return;
    _updater = AppScope.of(context).updater
      ..onOpenRequest = () => unawaited(_openIfRequested());
    // Nach dem ersten Bild: Vorher gibt es keinen Platz für einen Hinweis.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updater?.onOpenRequest = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _start() async {
    await _updater!.refreshInstall();
    await _openIfRequested();
    await _check();
  }

  Future<void> _openIfRequested() async {
    if (!await _updater!.takeOpenRequest()) return;
    if (!mounted || _pageOpen) return;
    _pageOpen = true;
    await AppUpdatePage.open(context);
    _pageOpen = false;
  }

  /// Wirklich nachgefragt wird höchstens einmal am Tag, darum kümmert sich
  /// der Updater.
  Future<void> _check() async {
    // Nur von der Startseite aus: Wer mitten in einem Ablauf steckt, soll
    // dort nicht unterbrochen werden.
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final version = await _updater!.autoCheck();
    if (version == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('update_hint'),
        content: Text('Neurohelp $version ist da.'),
        duration: const Duration(seconds: 8),
        // Sonst bleibt ein Hinweis mit Knopf stehen, bis man ihn wegwischt.
        persist: false,
        behavior: SnackBarBehavior.floating,
        // Über dem großen Knopf der Startseite, nicht darauf: Der Knopf ist
        // 40 plus eine Textzeile hoch und sitzt 48 über dem unteren Rand.
        margin: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          48 + 40 + MediaQuery.textScalerOf(context).scale(24) + 12,
        ),
        action: SnackBarAction(
          label: 'Ansehen',
          onPressed: () {
            if (mounted) unawaited(AppUpdatePage.open(context));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
