import 'dart:async';

import 'package:nysana_id/nysana_id.dart';

/// A scripted [IdBackend]: auth state, data and failures set by the test.
final class FakeIdBackend implements IdBackend {
  IdUser? user;

  // Auth scripts.
  Object? sendError;
  Object? verifyError;
  IdUser? verifyUser = alice;
  Object? googleError;
  IdUser? googleUser = alice;
  GoogleSignInStart googleStart = GoogleSignInStart.signedIn;
  Object? signOutError;

  // Data: userId -> person id (absent: no app_user row).
  final Map<String, String?> personIdOf = {};
  final Map<String, PersonRecord> records = {};
  final Map<String, List<ManagedPerson>> managed = {};
  final Set<String> operators = {};
  final Map<String, PendingClaim> claims = {};

  /// Every read throws this while set.
  Object? readError;

  /// Reads wait for this while set (to observe [ProfileLoading]).
  Completer<void>? gate;

  /// Backend calls, in order.
  final List<String> calls = [];

  final _auth = StreamController<void>.broadcast();
  final _background = StreamController<Object>.broadcast();

  /// The stored session becomes known (the first [authChanges] event).
  void restore([IdUser? restored]) {
    user = restored;
    _auth.add(null);
  }

  /// The session ends without a sign-out call: a failed token refresh or a
  /// sign-out elsewhere.
  void endSession() {
    user = null;
    _auth.add(null);
  }

  /// An auth event that does not change the user (token refreshed).
  void tokenRefreshed() => _auth.add(null);

  void backgroundSignInFails(Object error) => _background.add(error);

  @override
  IdUser? get currentUser => user;

  @override
  Stream<void> get authChanges => _auth.stream;

  @override
  Stream<Object> get backgroundSignInErrors => _background.stream;

  @override
  Future<void> sendEmailCode(String email) async {
    calls.add('sendEmailCode($email)');
    if (sendError case final e?) throw e;
  }

  @override
  Future<void> verifyEmailCode(String email, String code) async {
    calls.add('verifyEmailCode($email, $code)');
    if (verifyError case final e?) throw e;
    user = verifyUser;
    _auth.add(null);
  }

  @override
  Future<GoogleSignInStart> signInWithGoogle() async {
    calls.add('signInWithGoogle');
    if (googleError case final e?) throw e;
    if (googleStart == GoogleSignInStart.signedIn) {
      user = googleUser;
      _auth.add(null);
    }
    return googleStart;
  }

  @override
  Future<void> signOut() async {
    calls.add('signOut');
    user = null;
    _auth.add(null);
    if (signOutError case final e?) throw e;
  }

  Future<void> _read(String call) async {
    calls.add(call);
    if (gate case final g?) await g.future;
    if (readError case final e?) throw e;
  }

  @override
  Future<String?> ownPersonId(String userId) async {
    await _read('ownPersonId($userId)');
    return personIdOf[userId];
  }

  @override
  Future<List<PersonRecord>> people(List<String> ids) async {
    await _read('people(${ids.join(',')})');
    return [for (final id in ids) records[id]!];
  }

  @override
  Future<List<ManagedPerson>> managedPeople(String userId) async {
    await _read('managedPeople($userId)');
    return managed[userId] ?? const [];
  }

  @override
  Future<bool> isOperator(String userId) async {
    await _read('isOperator($userId)');
    return operators.contains(userId);
  }

  @override
  Future<PendingClaim?> pendingClaim(String userId) async {
    await _read('pendingClaim($userId)');
    return claims[userId];
  }

  @override
  Future<void> dispose() async {
    await _auth.close();
    await _background.close();
  }
}

const alice = IdUser(id: 'user-alice', email: 'alice@id.test');
const bob = IdUser(id: 'user-bob', email: 'bob@id.test');

PersonNames names(String family, String given, {String? latin}) => PersonNames(
  base: NameForm(familyName: family, givenName: given),
  ru: NameForm(familyName: family, givenName: given),
  latin: latin,
);

PersonRecord record(
  String id,
  int no, {
  String family = 'Иванова',
  String given = 'Анна',
  DateTime? birthDate,
  bool isMinorProfile = false,
}) => PersonRecord(
  personId: id,
  nysanaNo: no,
  names: names(family, given, latin: 'Ivanova Anna'),
  sex: PersonSex.female,
  country: 'KZ',
  birthDate: birthDate,
  isMinorProfile: isMinorProfile,
);
