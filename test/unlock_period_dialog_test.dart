import 'package:anki_gate/unlock_period_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the dialog keeps one size whatever the period', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: UnlockPeriodDialog(initialSeconds: 0))),
    );
    final dialog = find.byType(AlertDialog);
    final zero = tester.getSize(dialog);

    await tester.enterText(find.byType(TextField).at(1), '5');
    await tester.pump();
    expect(find.textContaining('For 5m after unlocking'), findsOneWidget);
    expect(tester.getSize(dialog), zero);

    await tester.enterText(find.byType(TextField).at(0), '99');
    await tester.pump();
    expect(tester.getSize(dialog), zero);
  });
}
