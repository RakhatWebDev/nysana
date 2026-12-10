import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';
import 'package:nysana_ui_example/main.dart';

void main() {
  setUp(() {
    // Tall enough that the lazy list builds every section.
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view
      ..physicalSize = const Size(800, 6000)
      ..devicePixelRatio = 1;
  });
  tearDown(
    () => TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
        .reset(),
  );

  testWidgets('shows every component', (tester) async {
    await tester.pumpWidget(const ShowcaseApp());
    await tester.pumpAndSettle();
    for (final type in [
      NysanaButton,
      NysanaTextField,
      NysanaCard,
      StatusChip,
      EmptyState,
      ErrorBanner,
      OfflineBanner,
      NysanaBottomBar,
    ]) {
      expect(find.byType(type), findsWidgets, reason: '$type');
    }
  });

  testWidgets('starts in Kazakh and light; switches language and theme', (
    tester,
  ) async {
    await tester.pumpWidget(const ShowcaseApp());
    await tester.pumpAndSettle();
    Brightness brightness() =>
        Theme.of(tester.element(find.byType(ShowcasePage))).brightness;

    expect(find.text('Қараңғы тақырып'), findsOneWidget);
    expect(find.text('Байланыс жоқ'), findsOneWidget);
    expect(brightness(), Brightness.light);

    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();
    expect(find.text('Тёмная тема'), findsOneWidget);
    expect(find.text('Нет связи'), findsOneWidget);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Dark theme'), findsOneWidget);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);
  });

  testWidgets('the confirm sheet reports the answer', (tester) async {
    await tester.pumpWidget(const ShowcaseApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Командадан шығу'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Шығу'));
    await tester.pumpAndSettle();
    expect(find.text('Жауап: расталды'), findsOneWidget);
  });
}
