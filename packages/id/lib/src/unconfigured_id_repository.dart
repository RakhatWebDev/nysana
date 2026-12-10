import 'id_error.dart';
import 'id_repository.dart';
import 'session.dart';

/// Nysana ID for a build without server settings (`AppConfig.isConfigured`
/// is false: CI, a build without defines). Always a guest; sign-in is not
/// available. The guest shell works fully.
final class UnconfiguredIdRepository implements IdRepository {
  const UnconfiguredIdRepository();

  @override
  Session get current => const GuestSession();

  @override
  Stream<Session> get sessions => Stream.value(const GuestSession());

  @override
  Future<IdResult> sendEmailCode(String email) async =>
      const IdResult.failed(IdError.unknown);

  @override
  Future<IdResult> verifyEmailCode(String email, String code) async =>
      const IdResult.failed(IdError.unknown);

  @override
  Future<IdResult> signInWithGoogle() async =>
      const IdResult.failed(IdError.googleUnavailable);

  /// Always ends as a guest, which it already is.
  @override
  Future<IdResult> signOut() async => const IdResult.ok();

  /// A no-op for a guest.
  @override
  Future<IdResult> refresh() async => const IdResult.ok();

  @override
  Future<void> dispose() async {}
}
