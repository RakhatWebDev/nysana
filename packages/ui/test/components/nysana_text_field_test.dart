import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

void main() {
  testWidgets('shows label, hint and error text', (tester) async {
    await tester.pumpHarness(
      const NysanaTextField(
        label: 'Email',
        hint: 'name@example.com',
        errorText: 'Required',
      ),
    );
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Required'), findsOneWidget);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(find.text('name@example.com'), findsOneWidget);
  });

  testWidgets('reports typing and submit, writes to the controller', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final changes = <String>[];
    String? submitted;
    await tester.pumpHarness(
      NysanaTextField(
        label: 'Name',
        controller: controller,
        onChanged: changes.add,
        onSubmitted: (v) => submitted = v,
      ),
    );
    await tester.enterText(find.byType(TextField), 'Әлия');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(changes, ['Әлия']);
    expect(submitted, 'Әлия');
    expect(controller.text, 'Әлия');
  });

  testWidgets('passes keyboard, obscuring and enabled through', (tester) async {
    await tester.pumpHarness(
      const NysanaTextField(
        label: 'Code',
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.next,
        obscureText: true,
        enabled: false,
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.keyboardType, TextInputType.number);
    expect(field.textInputAction, TextInputAction.next);
    expect(field.obscureText, isTrue);
    expect(field.enabled, isFalse);
  });
}
