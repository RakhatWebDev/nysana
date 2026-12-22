import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../support/harness.dart';

Widget _pane() => NysanaGlass(
  borderRadius: BorderRadius.circular(NysanaRadii.lg),
  child: const SizedBox(width: 200, height: 60, child: Text('on glass')),
);

void main() {
  testWidgets('draws frosted glass behind its child', (tester) async {
    await tester.pumpHarness(Center(child: _pane()));
    expect(find.text('on glass'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('turns solid when the system asks for more contrast', (
    tester,
  ) async {
    await tester.pumpHarness(
      MediaQuery(
        data: const MediaQueryData(highContrast: true),
        child: Center(child: _pane()),
      ),
    );
    expect(find.text('on glass'), findsOneWidget);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('turns solid when the theme switches glass off', (tester) async {
    final base = NysanaTheme.light();
    await tester.pumpWidget(
      MaterialApp(
        theme: base.copyWith(
          extensions: [
            base.extension<NysanaColors>()!,
            NysanaGlassStyle.light.copyWith(enabled: false),
          ],
        ),
        home: Scaffold(body: Center(child: _pane())),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('the bottom bar floats in a glass capsule', (tester) async {
    await tester.pumpHarness(
      Align(
        alignment: Alignment.bottomCenter,
        child: NysanaBottomBar(
          currentIndex: 0,
          onSelected: (_) {},
          items: const [
            NysanaBottomBarItem(icon: Icons.home_outlined, label: 'Home'),
            NysanaBottomBarItem(icon: Icons.person_outline, label: 'Profile'),
          ],
        ),
      ),
    );
    expect(
      find.ancestor(
        of: find.byType(NavigationBar),
        matching: find.byType(NysanaGlass),
      ),
      findsOneWidget,
    );
    expect(find.byType(BackdropFilter), findsOneWidget);
  });
}
