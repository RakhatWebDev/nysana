import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

  for (final brightness in Brightness.values) {
    testWidgets(
      '${brightness.name}: the label colour follows the field state',
      (tester) async {
        final s = NysanaTheme.of(brightness).colorScheme;
        final disabled = s.onSurface.withValues(
          alpha: NysanaOpacity.disabledContent,
        );
        final filled = TextEditingController(text: 'Әлия');
        final filledError = TextEditingController(text: 'aliya@');
        final filledOff = TextEditingController(text: 'KZ-10001');
        final focus = FocusNode();
        final focusError = FocusNode();
        addTearDown(() {
          for (final c in [filled, filledError, filledOff]) {
            c.dispose();
          }
          focus.dispose();
          focusError.dispose();
        });
        await tester.pumpHarness(
          SingleChildScrollView(
            child: Column(
              children: [
                const NysanaTextField(label: 'Empty'),
                NysanaTextField(label: 'Filled', controller: filled),
                NysanaTextField(label: 'Focused', focusNode: focus),
                const NysanaTextField(label: 'Error', errorText: 'e1'),
                NysanaTextField(
                  label: 'Filled error',
                  controller: filledError,
                  errorText: 'e2',
                ),
                NysanaTextField(
                  label: 'Focused error',
                  focusNode: focusError,
                  errorText: 'e3',
                ),
                const NysanaTextField(label: 'Off', enabled: false),
                NysanaTextField(
                  label: 'Filled off',
                  controller: filledOff,
                  enabled: false,
                ),
              ],
            ),
          ),
          brightness: brightness,
        );
        // The colour the label is painted with, after any transition.
        Color? label(String text) => tester
            .renderObject<RenderParagraph>(find.text(text))
            .text
            .style
            ?.color;

        expect(label('Empty'), s.onSurfaceVariant, reason: 'inline, idle');
        expect(label('Filled'), s.onSurfaceVariant, reason: 'floating, idle');
        expect(label('Focused'), s.onSurfaceVariant, reason: 'before focus');
        expect(label('Error'), s.error, reason: 'inline, error');
        expect(label('Filled error'), s.error, reason: 'floating, error');
        expect(label('Off'), disabled, reason: 'inline, disabled');
        expect(label('Filled off'), disabled, reason: 'floating, disabled');

        // Moves focus and lets the label finish moving: sinking back inline
        // and the style change after it are two 167 ms transitions. Not
        // pumpAndSettle: the focused field's cursor keeps blinking.
        Future<void> focusOn(FocusNode node) async {
          node.requestFocus();
          await tester.pump();
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 150));
          }
        }

        await focusOn(focus);
        expect(label('Focused'), s.primary, reason: 'focused');

        await focusOn(focusError);
        expect(label('Focused error'), s.error, reason: 'focused, error');
        expect(label('Focused'), s.onSurfaceVariant, reason: 'focus left');
      },
    );
  }
}
