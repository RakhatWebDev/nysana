import 'dart:async';

import 'error_mapping.dart';
import 'id_backend.dart';
import 'id_error.dart';
import 'id_repository.dart';
import 'minor.dart';
import 'session.dart';

final _emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
final _codePattern = RegExp(r'^\d{6}$');

/// The real [IdRepository]: a state machine over an [IdBackend].
///
/// The session is derived from [IdBackend.currentUser] on every
/// [IdBackend.authChanges] event (so repeated or replayed events are
/// harmless). A change of user starts a profile read; the read's result is
/// dropped if the session moved on meanwhile. A failed read is
/// [ProfileFailed], never [ProfileNone].
///
/// Owns [backend]: [dispose] disposes it too.
final class BackendIdRepository implements IdRepository {
  BackendIdRepository(
    IdBackend backend, {
    Duration emailCodeLifetime = const Duration(hours: 1),
    DateTime Function()? clock,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _backend = backend,
       _codeLifetime = emailCodeLifetime,
       _now = clock ?? DateTime.now,
       _onError = onError {
    _authSub = backend.authChanges.listen((_) => _onAuthChange());
    _backgroundSub = backend.backgroundSignInErrors.listen(_onBackgroundError);
  }

  final IdBackend _backend;

  /// The server's email code lifetime (GoTrue `otp_expiry`, 1 h by
  /// default). GoTrue rejects a wrong code and an expired one with the same
  /// `otp_expired`; a code sent less than this long ago is taken as wrong.
  final Duration _codeLifetime;
  final DateTime Function() _now;

  /// Sees every raw error (for logs). Nothing else does.
  final void Function(Object error, StackTrace stackTrace)? _onError;

  final _changes = StreamController<Session>.broadcast();
  late final StreamSubscription<void> _authSub;
  late final StreamSubscription<Object> _backgroundSub;
  final _codeSentAt = <String, DateTime>{};

  Session _current = const SessionRestoring();

  /// Bumped whenever a read result would be stale: a new user, a sign-out,
  /// a newer read.
  int _generation = 0;
  Future<IdResult>? _read;
  bool _signingOut = false;
  bool _disposed = false;

  @override
  Session get current => _current;

  @override
  Stream<Session> get sessions => Stream<Session>.multi((listener) {
    listener.add(_current);
    final sub = _changes.stream.listen(listener.add, onDone: listener.close);
    listener.onCancel = sub.cancel;
  });

  @override
  Future<IdResult> sendEmailCode(String email) async {
    final address = email.trim();
    if (!_emailPattern.hasMatch(address)) {
      return const IdResult.failed(IdError.invalidEmail);
    }
    try {
      await _backend.sendEmailCode(address);
    } catch (e, st) {
      return _fail(e, st);
    }
    _codeSentAt[address.toLowerCase()] = _now();
    return const IdResult.ok();
  }

  @override
  Future<IdResult> verifyEmailCode(String email, String code) async {
    final address = email.trim();
    final token = code.trim();
    if (!_emailPattern.hasMatch(address)) {
      return const IdResult.failed(IdError.invalidEmail);
    }
    if (!_codePattern.hasMatch(token)) {
      return const IdResult.failed(IdError.codeInvalid);
    }
    try {
      await _backend.verifyEmailCode(address, token);
    } catch (e, st) {
      final result = _fail(e, st);
      final sentAt = _codeSentAt[address.toLowerCase()];
      if (result.error == IdError.codeExpired &&
          sentAt != null &&
          _now().difference(sentAt) < _codeLifetime) {
        return const IdResult.failed(IdError.codeInvalid);
      }
      return result;
    }
    _codeSentAt.remove(address.toLowerCase());
    return _signedIn();
  }

  @override
  Future<IdResult> signInWithGoogle() async {
    try {
      final start = await _backend.signInWithGoogle();
      if (start == GoogleSignInStart.redirecting) return const IdResult.ok();
    } catch (e, st) {
      return _fail(e, st);
    }
    return _signedIn();
  }

  @override
  Future<IdResult> signOut() async {
    Object? failure;
    StackTrace trace = StackTrace.empty;
    _signingOut = true;
    try {
      await _backend.signOut();
    } catch (e, st) {
      failure = e;
      trace = st;
    } finally {
      _signingOut = false;
    }
    if (_backend.currentUser != null) {
      return _fail(failure ?? StateError('still signed in'), trace);
    }
    // The SDK drops the local session before calling the server, so a
    // failure here (offline) still leaves a guest.
    if (failure != null) _onError?.call(failure, trace);
    _generation++;
    _emit(const GuestSession());
    return const IdResult.ok();
  }

  @override
  Future<IdResult> refresh() {
    final current = _current;
    if (current is! SignedInSession) return Future.value(const IdResult.ok());
    if (current.profile is ProfileFailed) {
      _emit(current.copyWith(profile: const ProfileLoading()));
    }
    return _startRead(current.userId);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    await _authSub.cancel();
    await _backgroundSub.cancel();
    await _changes.close();
    await _backend.dispose();
  }

  void _onAuthChange() {
    if (_disposed) return;
    final user = _backend.currentUser;
    final current = _current;
    if (user == null) {
      if (current is SignedInSession) {
        _generation++;
        _emit(
          GuestSession(reason: _signingOut ? null : IdError.sessionExpired),
        );
      } else if (current is SessionRestoring) {
        _emit(const GuestSession());
      }
      return;
    }
    if (current is SignedInSession && current.userId == user.id) {
      if (current.email != user.email) {
        _emit(current.copyWith(email: user.email));
      }
      return;
    }
    _emit(
      SignedInSession(
        userId: user.id,
        email: user.email,
        profile: const ProfileLoading(),
      ),
    );
    unawaited(_startRead(user.id));
  }

  /// After a sign-in call succeeded: take up the new session and wait for
  /// its profile read, and for any read that superseded it (a [refresh]
  /// meanwhile), so the result reflects the latest one. A session that ended
  /// meanwhile is [IdError.sessionExpired].
  Future<IdResult> _signedIn() async {
    _onAuthChange();
    for (var read = _read; read != null; read = _read) {
      await read;
      if (identical(read, _read)) break;
    }
    return _current is SignedInSession
        ? const IdResult.ok()
        : const IdResult.failed(IdError.sessionExpired);
  }

  void _onBackgroundError(Object error) {
    final mapped = _fail(error, StackTrace.current).error!;
    // A web redirect's error can be replayed before the first auth event:
    // settle the session first.
    if (_current is SessionRestoring) _onAuthChange();
    if (mapped == IdError.cancelled) return;
    // The same failure again is a new value (notice + 1), so a listener
    // shows it again.
    if (_current case final GuestSession current) {
      _emit(
        GuestSession(
          reason: mapped,
          notice: current.reason == mapped ? current.notice + 1 : 0,
        ),
      );
    }
  }

  Future<IdResult> _startRead(String userId) =>
      _read = _readProfile(++_generation, userId);

  Future<IdResult> _readProfile(int generation, String userId) async {
    try {
      final personIdRead = _backend.ownPersonId(userId);
      final managedRead = _backend.managedPeople(userId);
      final operatorRead = _backend.isOperator(userId);
      await Future.wait<Object?>([personIdRead, managedRead, operatorRead]);
      final personId = await personIdRead;
      final managed = await managedRead;
      final ids = [?personId, for (final m in managed) m.personId];
      final peopleRead = ids.isEmpty
          ? Future.value(const <PersonRecord>[])
          : _backend.people(ids);
      final claimRead = personId == null
          ? _backend.pendingClaim(userId)
          : Future<PendingClaim?>.value();
      await Future.wait<Object?>([peopleRead, claimRead]);
      final byId = {for (final p in await peopleRead) p.personId: p};
      final current = _current;
      if (generation != _generation ||
          current is! SignedInSession ||
          current.userId != userId) {
        return const IdResult.ok();
      }
      final today = _now();
      _emit(
        SignedInSession(
          userId: userId,
          email: current.email,
          isOperator: await operatorRead,
          profile: personId == null
              ? ProfileNone(pendingClaim: await claimRead)
              : ProfileLoaded(profileOf(byId[personId]!)),
          wards: [
            for (final m in managed)
              _wardOf(byId[m.personId]!, m.relation, today),
          ],
        ),
      );
      return const IdResult.ok();
    } catch (e, st) {
      final mapped = _fail(e, st).error!;
      final error = mapped == IdError.network
          ? IdError.network
          : IdError.unknown;
      final current = _current;
      if (generation != _generation ||
          current is! SignedInSession ||
          current.userId != userId) {
        return IdResult.failed(error);
      }
      if (_backend.currentUser?.id != userId) {
        // The SDK dropped the session (refresh failed) before its event.
        _onAuthChange();
        return const IdResult.failed(IdError.sessionExpired);
      }
      _emit(current.copyWith(profile: ProfileFailed(error)));
      return IdResult.failed(error);
    }
  }

  IdResult _fail(Object error, StackTrace stackTrace) {
    _onError?.call(error, stackTrace);
    return IdResult.failed(idErrorOf(error));
  }

  void _emit(Session next) {
    if (_disposed || next == _current) return;
    _current = next;
    _changes.add(next);
  }
}

/// The session's [Profile] of a registry record.
Profile profileOf(PersonRecord r) => Profile(
  personId: r.personId,
  nysanaNo: r.nysanaNo,
  names: r.names,
  sex: r.sex,
  country: r.country,
  birthDate: r.birthDate,
  isMinorProfile: r.isMinorProfile,
  isPublic: r.isPublic,
);

Ward _wardOf(PersonRecord r, WardRelation relation, DateTime today) => Ward(
  personId: r.personId,
  nysanaNo: r.nysanaNo,
  names: r.names,
  isMinor: isMinorOn(
    birthDate: r.birthDate,
    isMinorProfile: r.isMinorProfile,
    today: today,
  ),
  relation: relation,
);
