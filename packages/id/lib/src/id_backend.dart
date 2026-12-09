import 'package:flutter/foundation.dart';

import 'session.dart';

/// A thin layer over Supabase: the auth calls and the profile reads.
///
/// [SupabaseIdBackend] is the real one. [BackendIdRepository] holds all the
/// logic (state, validation, error mapping) on top of it, so its unit tests
/// drive the real logic with a fake backend. Methods throw the SDK's raw
/// errors; the repository maps them to [IdError].
abstract interface class IdBackend {
  /// The user of the current auth session, or null for a guest.
  IdUser? get currentUser;

  /// Fires when the auth session may have changed: once right after
  /// listening (the stored session is known), then on every sign-in,
  /// sign-out, token refresh or change from another tab. Listeners re-read
  /// [currentUser]; a repeated event is harmless.
  Stream<void> get authChanges;

  /// Failures of sign-ins that no call started, raw: on the web, the
  /// Google-rendered button and the return from the OAuth redirect (an error
  /// in the URL, a failed code exchange). Each failure once: a replay of one
  /// already reported is not repeated.
  Stream<Object> get backgroundSignInErrors;

  /// Sends a one-time sign-in code; creates the user if new.
  Future<void> sendEmailCode(String email);

  /// Signs in with the code from [sendEmailCode].
  Future<void> verifyEmailCode(String email, String code);

  /// Google sign-in started by a call (the app's own button).
  Future<GoogleSignInStart> signInWithGoogle();

  /// Signs out of Supabase and of Google.
  Future<void> signOut();

  /// `app_user.person_id` of [userId]; null when there is no `app_user` row
  /// or no person linked to it.
  Future<String?> ownPersonId(String userId);

  /// The people [ids] (`person_full` and their `person_name` forms), in the
  /// order of [ids].
  Future<List<PersonRecord>> people(List<String> ids);

  /// The people [userId] manages: active `person_manager` rows, oldest first.
  Future<List<ManagedPerson>> managedPeople(String userId);

  /// Whether [userId] is a platform operator.
  Future<bool> isOperator(String userId);

  /// The latest pending `claim_profile` request of [userId], if any.
  Future<PendingClaim?> pendingClaim(String userId);

  Future<void> dispose();
}

/// The signed-in auth user.
@immutable
final class IdUser {
  const IdUser({required this.id, this.email});

  final String id;
  final String? email;

  @override
  bool operator ==(Object other) =>
      other is IdUser && other.id == id && other.email == email;

  @override
  int get hashCode => Object.hash(id, email);

  @override
  String toString() => 'IdUser($id, $email)';
}

/// What [IdBackend.signInWithGoogle] did.
enum GoogleSignInStart {
  /// Signed in to Supabase with Google's ID token.
  signedIn,

  /// Left for Google's page (the web redirect fallback); the session arrives
  /// when the app is opened again.
  redirecting,
}

/// A registry record as read by [IdBackend.people].
@immutable
final class PersonRecord {
  const PersonRecord({
    required this.personId,
    required this.nysanaNo,
    required this.names,
    this.sex,
    this.country,
    this.birthDate,
    this.isMinorProfile = false,
    this.isPublic = false,
  });

  final String personId;
  final int nysanaNo;
  final PersonNames names;
  final PersonSex? sex;
  final String? country;
  final DateTime? birthDate;

  /// `person.is_minor_profile`.
  final bool isMinorProfile;

  /// Consent granted with `results_publication`: the public page is on.
  final bool isPublic;

  @override
  bool operator ==(Object other) =>
      other is PersonRecord &&
      other.personId == personId &&
      other.nysanaNo == nysanaNo &&
      other.names == names &&
      other.sex == sex &&
      other.country == country &&
      other.birthDate == birthDate &&
      other.isMinorProfile == isMinorProfile &&
      other.isPublic == isPublic;

  @override
  int get hashCode => Object.hash(
    personId,
    nysanaNo,
    names,
    sex,
    country,
    birthDate,
    isMinorProfile,
    isPublic,
  );
}

/// An active `person_manager` row.
@immutable
final class ManagedPerson {
  const ManagedPerson({required this.personId, required this.relation});

  final String personId;
  final WardRelation relation;

  @override
  bool operator ==(Object other) =>
      other is ManagedPerson &&
      other.personId == personId &&
      other.relation == relation;

  @override
  int get hashCode => Object.hash(personId, relation);
}
