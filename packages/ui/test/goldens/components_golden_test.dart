// Golden images of every component in both themes. Regenerate on Windows
// only (`flutter test --update-goldens`): font rasterisation differs
// between operating systems, so CI compares on windows-latest.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_ui/nysana_ui.dart';

const _width = 400.0;

/// The focused field of the text_field golden, focused in its `act`.
FocusNode? _textFieldFocus;

/// One golden per brightness: [build] on a [_width]×[height] surface in
/// [locale] (Kazakh by default, so the goldens show its letters), saved as
/// `png/<name>_<light|dark>.png`.
void _golden(
  String name, {
  required double height,
  required Widget Function() build,
  Locale locale = const Locale('kk'),
  Widget Function()? bottomBar,
  Future<void> Function(WidgetTester tester)? act,
}) {
  for (final brightness in Brightness.values) {
    testWidgets('$name ${brightness.name}', (tester) async {
      tester.view
        ..physicalSize = Size(_width, height)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NysanaTheme.of(brightness),
          locale: locale,
          localizationsDelegates: NysanaUiLocalizations.localizationsDelegates,
          supportedLocales: NysanaUiLocalizations.supportedLocales,
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(NysanaSpacing.lg),
              child: build(),
            ),
            bottomNavigationBar: bottomBar?.call(),
          ),
        ),
      );
      if (act != null) await act(tester);
      await tester.pump();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('png/${name}_${brightness.name}.png'),
      );
    });
  }
}

Widget _column(List<Widget> children) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    for (final (i, child) in children.indexed) ...[
      if (i > 0) const SizedBox(height: NysanaSpacing.md),
      child,
    ],
  ],
);

void main() {
  _golden(
    'typography',
    height: 420,
    build: () => Builder(
      builder: (context) {
        final t = Theme.of(context).textTheme;
        const letters = 'Әә Ғғ Ққ Ңң Өө Ұұ Үү Һһ Іі';
        return _column([
          Text('Nysana Live', style: t.headlineMedium),
          Text('Қазақ садақ атуы', style: t.titleLarge),
          for (final w in [
            FontWeight.w400,
            FontWeight.w500,
            FontWeight.w600,
            FontWeight.w700,
          ])
            Text(
              '${w.value}  $letters',
              style: t.bodyLarge!.copyWith(fontWeight: w),
            ),
          Text(
            'Жарыс нәтижелері қазақ, орыс және ағылшын тілдерінде.',
            style: t.bodyMedium,
          ),
          Text('Соревнования · Tournaments', style: t.labelLarge),
        ]);
      },
    ),
  );

  _golden(
    'button',
    height: 440,
    build: () => _column([
      NysanaButton(label: 'Тіркелу', onPressed: () {}),
      NysanaButton(label: 'Қосу', icon: Icons.add, onPressed: () {}),
      NysanaButton(
        label: 'Өңдеу',
        variant: NysanaButtonVariant.secondary,
        onPressed: () {},
      ),
      NysanaButton(
        label: 'Бас тарту',
        variant: NysanaButtonVariant.text,
        onPressed: () {},
      ),
      NysanaButton(label: 'Сақтау', loading: true, onPressed: () {}),
      const NysanaButton(label: 'Жіберу', onPressed: null),
      NysanaButton(label: 'Кіру', expanded: true, onPressed: () {}),
    ]),
    // Let the indeterminate spinner draw an arc rather than a dot.
    act: (tester) => tester.pump(const Duration(milliseconds: 400)),
  );

  _golden(
    'text_field',
    height: 500,
    // Idle (empty, filled), focused, error (filled, empty), disabled
    // (empty, filled): each state has its own label colour and fill.
    build: () {
      TextEditingController text(String value) {
        final c = TextEditingController(text: value);
        addTearDown(c.dispose);
        return c;
      }

      final focus = _textFieldFocus = FocusNode();
      addTearDown(focus.dispose);
      return _column([
        const NysanaTextField(label: 'Аты-жөні', hint: 'Әлия'),
        NysanaTextField(label: 'Аты-жөні', controller: text('Әлия Нұрланқызы')),
        NysanaTextField(label: 'Қала', hint: 'Атырау', focusNode: focus),
        NysanaTextField(
          label: 'Электрондық пошта',
          controller: text('aliya@'),
          errorText: 'Поштаны тексеріңіз',
        ),
        const NysanaTextField(label: 'Телефон', errorText: 'Нөмірді енгізіңіз'),
        const NysanaTextField(label: 'Нөмір', enabled: false),
        NysanaTextField(
          label: 'Nysana ID',
          controller: text('KZ-10001'),
          enabled: false,
        ),
      ]);
    },
    act: (tester) async {
      // A steady caret instead of a blinking one, so the frame is stable.
      EditableText.debugDeterministicCursor = true;
      addTearDown(() => EditableText.debugDeterministicCursor = false);
      _textFieldFocus!.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    },
  );

  _golden(
    'card',
    height: 220,
    build: () => _column([
      NysanaCard(
        onTap: () {},
        child: Builder(
          builder: (context) {
            final t = Theme.of(context).textTheme;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Атырау кубогы', style: t.titleMedium),
                const SizedBox(height: NysanaSpacing.xs),
                Text('Қаңтар 2027 · Пута, Қалқан', style: t.bodyMedium),
                const SizedBox(height: NysanaSpacing.md),
                const StatusChip(
                  label: 'Тіркеу ашық',
                  kind: StatusKind.success,
                ),
              ],
            );
          },
        ),
      ),
      const NysanaCard(child: Text('Қарапайым карточка')),
    ]),
  );

  _golden(
    'status_chip',
    height: 140,
    build: () => const Wrap(
      spacing: NysanaSpacing.sm,
      runSpacing: NysanaSpacing.sm,
      children: [
        StatusChip(label: 'Жоба'),
        StatusChip(
          label: 'Расталды',
          kind: StatusKind.success,
          icon: Icons.check,
        ),
        StatusChip(
          label: 'Күтуде',
          kind: StatusKind.warning,
          icon: Icons.schedule,
        ),
        StatusChip(
          label: 'Қабылданбады',
          kind: StatusKind.error,
          icon: Icons.close,
        ),
        StatusChip(
          label: 'Ақпарат',
          kind: StatusKind.info,
          icon: Icons.info_outline,
        ),
      ],
    ),
  );

  _golden(
    'empty_state',
    height: 320,
    build: () => EmptyState(
      icon: Icons.emoji_events_outlined,
      title: 'Әзірге турнир жоқ',
      message: 'Жаңа турнирлер осында пайда болады.',
      actionLabel: 'Турнир құру',
      onAction: () {},
    ),
  );

  _golden(
    'banners',
    height: 230,
    build: () => _column([
      ErrorBanner(onRetry: () {}),
      ErrorBanner(message: 'Нәтижелер жүктелмеді', onRetry: () {}),
      const OfflineBanner(),
    ]),
  );

  _golden(
    'banners_ru',
    height: 230,
    locale: const Locale('ru'),
    build: () => _column([
      ErrorBanner(onRetry: () {}),
      ErrorBanner(message: 'Не удалось загрузить результаты', onRetry: () {}),
      const OfflineBanner(),
    ]),
  );

  _golden(
    'confirm_sheet',
    height: 480,
    build: () => Builder(
      builder: (context) => TextButton(
        onPressed: () => showConfirmSheet(
          context,
          title: 'Командадан шығасыз ба?',
          message: 'Кейін қайта қосыла аласыз.',
          confirmLabel: 'Шығу',
        ),
        child: const Text('open'),
      ),
    ),
    act: (tester) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    },
  );

  _golden(
    'bottom_bar',
    height: 200,
    build: () => const Text('Турнирлер'),
    bottomBar: () => NysanaBottomBar(
      currentIndex: 1,
      onSelected: (_) {},
      items: const [
        NysanaBottomBarItem(icon: Icons.home_outlined, label: 'Басты'),
        NysanaBottomBarItem(
          icon: Icons.emoji_events_outlined,
          selectedIcon: Icons.emoji_events,
          label: 'Турнирлер',
        ),
        NysanaBottomBarItem(icon: Icons.leaderboard_outlined, label: 'Лига'),
        NysanaBottomBarItem(
          icon: Icons.fitness_center_outlined,
          label: 'Жаттығу',
        ),
        NysanaBottomBarItem(icon: Icons.person_outline, label: 'Профиль'),
      ],
    ),
  );
}
