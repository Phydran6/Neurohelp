import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neurohelp/app/startup.dart';

void main() {
  testWidgets('ein gescheiterter Start zeigt eine ruhige Meldung mit Details', (
    tester,
  ) async {
    await tester.pumpWidget(
      StartupFailureApp(
        error: StateError('Datenbank ließ sich nicht öffnen'),
        stackTrace: StackTrace.current,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('startup_failure')), findsOneWidget);
    expect(find.text('Neurohelp kommt gerade nicht in Gang'), findsOneWidget);
    expect(find.byKey(const Key('support_contact')), findsOneWidget);

    // Die Details sind zugeklappt und lassen sich öffnen.
    expect(find.byKey(const Key('error_details_text')), findsNothing);
    await tester.tap(find.byKey(const Key('error_details')));
    await tester.pumpAndSettle();

    final details = tester.widget<SelectableText>(
      find.byKey(const Key('error_details_text')),
    );
    expect(details.data, contains('Datenbank ließ sich nicht öffnen'));
  });
}
