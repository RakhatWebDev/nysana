import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

/// An adapter with the app's own button (as on Android).
final class _PlainGoogle implements GoogleAuthAdapter {
  @override
  Future<GoogleCredential> authenticate() => throw UnimplementedError();

  @override
  Stream<GoogleCredential> get credentials => const Stream.empty();

  @override
  Future<void> signOut() async {}
}

/// An adapter with Google's own button (as on the web).
final class _RenderedGoogle extends _PlainGoogle
    implements GoogleRenderedButton {
  _RenderedGoogle({required this.isAvailable});

  final bool isAvailable;
  String? locale;

  @override
  Future<bool> get available async => isAvailable;

  @override
  Widget button({String? locale}) {
    this.locale = locale;
    return const Text('GOOGLE-RENDERED');
  }
}

Future<void> _pump(
  WidgetTester tester,
  IdRepository id, {
  GoogleAuthAdapter? google,
  Widget child = const SingleChildScrollView(child: IdSignInPanel()),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        idRepositoryProvider.overrideWithValue(id),
        googleAuthAdapterProvider.overrideWithValue(google),
      ],
      child: MaterialApp(
        theme: NysanaTheme.light(),
        locale: const Locale('ru'),
        supportedLocales: NysanaIdLocalizations.supportedLocales,
        localizationsDelegates: const [
          NysanaIdLocalizations.delegate,
          ...NysanaUiLocalizations.localizationsDelegates,
        ],
        builder: (context, child) => IdNoticeListener(child: child!),
        home: Scaffold(body: child),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

const _email = 'aidar@example.kz';

Future<void> _sendCode(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField), _email);
  await tester.tap(find.text('Получить код'));
  await tester.pumpAndSettle();
}

void main() {
  group('email code', () {
    testWidgets('sends the code, then signs in with it', (tester) async {
      final id = FakeIdRepository();
      await _pump(tester, id);
      await _sendCode(tester);
      expect(id.calls, ['sendEmailCode($_email)']);
      expect(find.textContaining(_email), findsOneWidget);

      await tester.enterText(find.byType(TextField), '12a3456');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      expect(id.calls.last, 'verifyEmailCode($_email, 123456)');
    });

    testWidgets('a malformed address shows under the field', (tester) async {
      final id = FakeIdRepository()
        ..onSendEmailCode = (_) async =>
            const IdResult.failed(IdError.invalidEmail);
      await _pump(tester, id);
      await _sendCode(tester);
      expect(
        find.text(
          'Похоже, в адресе почты ошибка. Проверьте его и попробуйте снова.',
        ),
        findsOneWidget,
      );
      expect(find.byType(ErrorBanner), findsNothing);
      expect(find.text('Код из письма'), findsNothing);
    });

    testWidgets('a wrong code shows under the code field', (tester) async {
      final id = FakeIdRepository()
        ..onVerifyEmailCode = (_, _) async =>
            const IdResult.failed(IdError.codeExpired);
      await _pump(tester, id);
      await _sendCode(tester);
      await tester.enterText(find.byType(TextField), '123456');
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      expect(
        find.text('Срок действия кода истёк. Запросите новый.'),
        findsOneWidget,
      );
    });

    testWidgets('no connection: a banner whose «Повторить» sends again', (
      tester,
    ) async {
      var fail = true;
      final id = FakeIdRepository()
        ..onSendEmailCode = (_) async =>
            fail ? const IdResult.failed(IdError.network) : const IdResult.ok();
      await _pump(tester, id);
      await _sendCode(tester);
      expect(find.byType(ErrorBanner), findsOneWidget);
      expect(
        find.text('Нет связи. Проверьте интернет и попробуйте снова.'),
        findsOneWidget,
      );

      fail = false;
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(id.calls, ['sendEmailCode($_email)', 'sendEmailCode($_email)']);
      expect(find.byType(ErrorBanner), findsNothing);
      expect(find.text('Код из письма'), findsOneWidget);
    });

    testWidgets('resend uses the same address; «Другая почта» goes back', (
      tester,
    ) async {
      final id = FakeIdRepository();
      await _pump(tester, id);
      await _sendCode(tester);
      await tester.tap(find.text('Отправить код ещё раз'));
      await tester.pumpAndSettle();
      expect(id.calls, ['sendEmailCode($_email)', 'sendEmailCode($_email)']);
      expect(find.text('Новый код отправлен.'), findsOneWidget);

      await tester.tap(find.text('Другая почта'));
      await tester.pumpAndSettle();
      expect(find.text('Получить код'), findsOneWidget);
      expect(find.text('Код из письма'), findsNothing);
    });

    testWidgets('a busy step disables the button (no double send)', (
      tester,
    ) async {
      final pending = Completer<IdResult>();
      final id = FakeIdRepository()..onSendEmailCode = (_) => pending.future;
      await _pump(tester, id);
      await tester.enterText(find.byType(TextField), _email);
      await tester.tap(find.text('Получить код'));
      await tester.pump();
      await tester.tap(find.text('Получить код'));
      await tester.pump();
      expect(id.calls, ['sendEmailCode($_email)']);
      pending.complete(const IdResult.ok());
      await tester.pumpAndSettle();
    });
  });

  group('Google', () {
    testWidgets('no adapter: no Google button', (tester) async {
      await _pump(tester, FakeIdRepository());
      expect(find.text('Войти через Google'), findsNothing);
      expect(find.text('или по почте'), findsNothing);
    });

    testWidgets('the app button signs in; a cancel shows nothing', (
      tester,
    ) async {
      final id = FakeIdRepository()
        ..onSignInWithGoogle = () async =>
            const IdResult.failed(IdError.cancelled);
      await _pump(tester, id, google: _PlainGoogle());
      await tester.tap(find.text('Войти через Google'));
      await tester.pumpAndSettle();
      expect(id.calls, ['signInWithGoogle']);
      expect(find.byType(ErrorBanner), findsNothing);
    });

    testWidgets('a Google failure: banner, «Повторить» tries again', (
      tester,
    ) async {
      final id = FakeIdRepository()
        ..onSignInWithGoogle = () async =>
            const IdResult.failed(IdError.googleUnavailable);
      await _pump(tester, id, google: _PlainGoogle());
      await tester.tap(find.text('Войти через Google'));
      await tester.pumpAndSettle();
      expect(
        find.text('Вход через Google сейчас недоступен. Войдите по почте.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(id.calls, ['signInWithGoogle', 'signInWithGoogle']);
    });

    testWidgets('Google\'s own button when available, in the UI language', (
      tester,
    ) async {
      final google = _RenderedGoogle(isAvailable: true);
      await _pump(tester, FakeIdRepository(), google: google);
      expect(find.text('GOOGLE-RENDERED'), findsOneWidget);
      expect(find.text('Войти через Google'), findsNothing);
      expect(google.locale, 'ru');
    });

    testWidgets('the app button when Google\'s is not available', (
      tester,
    ) async {
      await _pump(
        tester,
        FakeIdRepository(),
        google: _RenderedGoogle(isAvailable: false),
      );
      expect(find.text('GOOGLE-RENDERED'), findsNothing);
      expect(find.text('Войти через Google'), findsOneWidget);
    });
  });

  group('IdNoticeListener', () {
    testWidgets('shows a new guest reason once; a cancel shows nothing', (
      tester,
    ) async {
      final id = FakeIdRepository();
      await _pump(tester, id, child: const SizedBox());
      id.session = const GuestSession(reason: IdError.sessionExpired);
      await tester.pumpAndSettle();
      expect(find.text('Сеанс завершён. Войдите снова.'), findsOneWidget);

      ScaffoldMessenger.of(
        tester.element(find.byType(SizedBox).first),
      ).removeCurrentSnackBar();
      id.session = const GuestSession(reason: IdError.cancelled);
      await tester.pumpAndSettle();
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
