import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';

import 'support/fake_backend.dart';

void main() {
  test('idRepositoryProvider throws until the app overrides it', () {
    final container = ProviderContainer.test();
    expect(
      () => container.read(idRepositoryProvider),
      throwsA(
        predicate(
          (Object e) =>
              e.toString().contains('idRepositoryProvider is not set'),
        ),
      ),
    );
  });

  test('googleAuthAdapterProvider is null until the app overrides it', () {
    final container = ProviderContainer.test();
    expect(container.read(googleAuthAdapterProvider), isNull);
  });

  test('registryRepositoryProvider throws until the app overrides it', () {
    final container = ProviderContainer.test();
    expect(
      () => container.read(registryRepositoryProvider),
      throwsA(
        isA<ProviderException>().having(
          (e) => e.exception,
          'exception',
          isA<UnimplementedError>(),
        ),
      ),
    );
  });

  test('sessionProvider follows the repository', () async {
    final id = FakeIdRepository();
    addTearDown(id.dispose);
    final container = ProviderContainer.test(
      overrides: [idRepositoryProvider.overrideWithValue(id)],
    );
    final seen = <Session?>[];
    container.listen(
      sessionProvider,
      (_, next) => seen.add(next.value),
      fireImmediately: true,
    );
    expect(await container.read(sessionProvider.future), const GuestSession());

    const signedIn = SignedInSession(userId: 'u1', profile: ProfileNone());
    id.session = signedIn;
    await pumpEventQueue();
    expect(container.read(sessionProvider).value, signedIn);
    expect(seen.last, signedIn);
  });

  test(
    'sessionProvider over the real repository: restoring → signed in',
    () async {
      final backend = FakeIdBackend();
      final container = ProviderContainer.test(
        overrides: [
          idRepositoryProvider.overrideWith((ref) {
            final repo = BackendIdRepository(backend);
            ref.onDispose(repo.dispose);
            return repo;
          }),
        ],
      );
      container.listen(sessionProvider, (_, _) {});
      expect(
        await container.read(sessionProvider.future),
        const SessionRestoring(),
      );

      backend.restore(alice);
      await pumpEventQueue();
      expect(
        container.read(sessionProvider).value,
        SignedInSession(
          userId: alice.id,
          email: alice.email,
          profile: const ProfileNone(),
        ),
      );
    },
  );
}
