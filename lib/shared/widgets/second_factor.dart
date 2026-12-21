import 'package:flutter/material.dart';

import '../../core/account/account_repository.dart';
import '../../core/di/app_services.dart';

/// Führt [action] aus und fragt den zweiten Faktor ab, **falls** das Backend
/// ihn dafür verlangt (Konzept, Abschnitt 13: MFA bei sensiblen Aktionen).
///
/// Ohne das war Zwei-Faktor eine Sackgasse: Nach einer neuen Anmeldung lehnt
/// Supabase das Ändern des Passworts und das Entfernen des Faktors ab,
/// solange kein Code nachgereicht wurde – und die App hatte keine Stelle, an
/// der man ihn hätte eintippen können.
///
/// Wer keinen zweiten Faktor hat, merkt davon nichts.
///
/// [retry] ersetzt [action] beim zweiten Anlauf. Das braucht das Zurücksetzen
/// des Passworts: Der Code aus der Mail ist da schon verbraucht.
Future<T> withSecondFactor<T>(
  BuildContext context,
  Future<T> Function() action, {
  Future<T> Function()? retry,
}) async {
  // Vor dem ersten Warten holen: Meldet sich der User unterwegs an, tauscht
  // die App die Seite aus, und dieser Kontext ist weg.
  final navigator = Navigator.of(context, rootNavigator: true);
  final account = AppScope.of(context).account;

  var attempt = action;
  while (true) {
    try {
      return await attempt();
    } on AccountException catch (error) {
      if (error.failure != AccountFailure.secondFactorRequired) rethrow;
      if (!navigator.mounted) rethrow;

      final passed = await showDialog<bool>(
        context: navigator.context,
        barrierDismissible: false,
        builder: (_) => _SecondFactorDialog(account: account),
      );
      if (passed != true) {
        throw AccountException(
          AccountFailure.secondFactorRequired,
          'Ohne den Code aus deiner Authenticator-App geht das nicht. Es ist '
          'alles geblieben, wie es war.',
          error.technical,
        );
      }
      attempt = retry ?? action;
    }
  }
}

class _SecondFactorDialog extends StatefulWidget {
  const _SecondFactorDialog({required this.account});

  final AccountRepository account;

  @override
  State<_SecondFactorDialog> createState() => _SecondFactorDialogState();
}

class _SecondFactorDialogState extends State<_SecondFactorDialog> {
  final _code = TextEditingController();
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });

    try {
      await widget.account.verifySecondFactor(_code.text);
      if (mounted) Navigator.of(context).pop(true);
    } on AccountException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _problem = error.details ?? 'Das hat gerade nicht geklappt.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AlertDialog(
      key: const Key('second_factor_dialog'),
      title: const Text('Kurz bestätigen'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Dafür brauche ich einmal die sechs Ziffern aus deiner '
            'Authenticator-App. Brichst du ab, bleibt alles, wie es ist.',
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('second_factor_code'),
            controller: _code,
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Code'),
            onSubmitted: (_) => _submit(),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 12),
            Text(
              _problem!,
              key: const Key('second_factor_problem'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('second_factor_cancel'),
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          key: const Key('second_factor_submit'),
          onPressed: _busy ? null : _submit,
          child: const Text('Bestätigen'),
        ),
      ],
    );
  }
}
