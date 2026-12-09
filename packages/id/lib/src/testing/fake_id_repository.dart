import 'dart:async';

import '../id_error.dart';
import '../id_repository.dart';
import '../session.dart';

/// An in-memory [IdRepository] for app widget tests: set [session] to script
/// what the app sees, and the `on…` handlers to script the commands.
///
/// ```dart
/// final id = FakeIdRepository(const GuestSession());
/// id.onVerifyEmailCode = (email, code) async {
///   id.session = const SignedInSession(userId: 'u1', profile: ProfileNone());
///   return const IdResult.ok();
/// };
/// await tester.pumpWidget(ProviderScope(
///   overrides: [idRepositoryProvider.overrideWithValue(id)],
///   child: const App(),
/// ));
/// ```
final class FakeIdRepository implements IdRepository {
  FakeIdRepository([Session initial = const GuestSession()])
    : _session = initial;

  Session _session;
  final _changes = StreamController<Session>.broadcast();

  /// The commands called, in order: `sendEmailCode(a@b.kz)`,
  /// `verifyEmailCode(a@b.kz, 123456)`, `signInWithGoogle`, `signOut`,
  /// `refresh`.
  final List<String> calls = [];

  /// Command handlers. Unset: success, and [signOut] makes a guest.
  Future<IdResult> Function(String email)? onSendEmailCode;
  Future<IdResult> Function(String email, String code)? onVerifyEmailCode;
  Future<IdResult> Function()? onSignInWithGoogle;
  Future<IdResult> Function()? onSignOut;
  Future<IdResult> Function()? onRefresh;

  /// The session the app sees. Setting it emits on [sessions]; after
  /// [dispose] it is ignored.
  Session get session => _session;
  set session(Session next) {
    if (_changes.isClosed || next == _session) return;
    _session = next;
    _changes.add(next);
  }

  @override
  Session get current => _session;

  @override
  Stream<Session> get sessions => Stream<Session>.multi((listener) {
    listener.add(_session);
    final sub = _changes.stream.listen(listener.add, onDone: listener.close);
    listener.onCancel = sub.cancel;
  });

  @override
  Future<IdResult> sendEmailCode(String email) {
    calls.add('sendEmailCode($email)');
    return onSendEmailCode?.call(email) ?? _ok;
  }

  @override
  Future<IdResult> verifyEmailCode(String email, String code) {
    calls.add('verifyEmailCode($email, $code)');
    return onVerifyEmailCode?.call(email, code) ?? _ok;
  }

  @override
  Future<IdResult> signInWithGoogle() {
    calls.add('signInWithGoogle');
    return onSignInWithGoogle?.call() ?? _ok;
  }

  @override
  Future<IdResult> signOut() {
    calls.add('signOut');
    if (onSignOut case final handler?) return handler();
    session = const GuestSession();
    return _ok;
  }

  @override
  Future<IdResult> refresh() {
    calls.add('refresh');
    return onRefresh?.call() ?? _ok;
  }

  @override
  Future<void> dispose() => _changes.close();

  /// A new completed future per call: one shared static future would be
  /// created in the first test's zone, and awaiting it from a later
  /// `testWidgets` (another fake-async zone) never completes.
  static Future<IdResult> get _ok => Future.value(const IdResult.ok());
}
