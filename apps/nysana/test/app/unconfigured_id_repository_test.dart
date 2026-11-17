import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/app/unconfigured_id_repository.dart';
import 'package:nysana_id/nysana_id.dart';

void main() {
  const repo = UnconfiguredIdRepository();

  test('is always a guest', () async {
    expect(repo.current, const GuestSession());
    expect(await repo.sessions.toList(), [const GuestSession()]);
  });

  test('refresh and sign-out succeed as no-ops', () async {
    expect(await repo.refresh(), const IdResult.ok());
    expect(await repo.signOut(), const IdResult.ok());
  });

  test('sign-in is unavailable', () async {
    expect(
      await repo.signInWithGoogle(),
      const IdResult.failed(IdError.googleUnavailable),
    );
    expect(
      await repo.sendEmailCode('a@b.kz'),
      const IdResult.failed(IdError.unknown),
    );
    expect(
      await repo.verifyEmailCode('a@b.kz', '123456'),
      const IdResult.failed(IdError.unknown),
    );
  });

  test('dispose does nothing', () async {
    await repo.dispose();
    expect(repo.current, const GuestSession());
  });
}
