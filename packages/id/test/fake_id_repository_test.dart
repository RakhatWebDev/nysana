import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

void main() {
  late FakeIdRepository id;

  setUp(() => id = FakeIdRepository());
  tearDown(() => id.dispose());

  test('emits the current session, then each one set', () async {
    final seen = <Session>[];
    final sub = id.sessions.listen(seen.add);
    addTearDown(sub.cancel);
    const signedIn = SignedInSession(userId: 'u1', profile: ProfileLoading());
    id.session = signedIn;
    await pumpEventQueue();
    expect(seen, [const GuestSession(), signedIn]);
    expect(id.current, signedIn);
  });

  test('commands succeed by default and are recorded', () async {
    expect(await id.sendEmailCode('a@id.test'), const IdResult.ok());
    expect(
      await id.verifyEmailCode('a@id.test', '123456'),
      const IdResult.ok(),
    );
    expect(await id.signInWithGoogle(), const IdResult.ok());
    expect(await id.refresh(), const IdResult.ok());
    expect(id.calls, [
      'sendEmailCode(a@id.test)',
      'verifyEmailCode(a@id.test, 123456)',
      'signInWithGoogle',
      'refresh',
    ]);
  });

  test('sign-out makes a guest by default', () async {
    id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
    await id.signOut();
    expect(id.current, const GuestSession());
  });

  test('setting the session after dispose is ignored', () async {
    await id.dispose();
    id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
    expect(id.current, const GuestSession());
  });

  test('handlers script the outcome', () async {
    id.onVerifyEmailCode = (email, code) async {
      id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
      return const IdResult.ok();
    };
    id.onSendEmailCode = (_) async =>
        const IdResult.failed(IdError.rateLimited);
    expect(
      await id.sendEmailCode('a@id.test'),
      const IdResult.failed(IdError.rateLimited),
    );
    await id.verifyEmailCode('a@id.test', '123456');
    expect(id.current, isA<SignedInSession>());
  });
}
