import 'package:flutter/foundation.dart';

import 'id_error.dart';
import 'minor.dart' as minor;

/// Who is using the app right now (platform spec §3).
///
/// The first value of [IdRepository.sessions] is [SessionRestoring]; it
/// lasts until the stored session is known. Then exactly one of
/// [GuestSession] and [SignedInSession].
@immutable
sealed class Session {
  const Session();
}

/// The stored session is not known yet (app start).
final class SessionRestoring extends Session {
  const SessionRestoring();

  @override
  bool operator ==(Object other) => other is SessionRestoring;

  @override
  int get hashCode => (SessionRestoring).hashCode;

  @override
  String toString() => 'SessionRestoring()';
}

/// Nobody is signed in. A guest sees public content (spec §3.1).
final class GuestSession extends Session {
  const GuestSession({this.reason, this.notice = 0});

  /// Why the person became a guest when it was not their own doing:
  /// [IdError.sessionExpired] right after the session could not be renewed
  /// or was ended elsewhere, or the error of a sign-in that no call started:
  /// the Google-rendered button on the web, or the return from the web
  /// OAuth redirect (an error in the URL, a failed code exchange). Null
  /// otherwise. It is set once: the next session change replaces it.
  ///
  /// Show it through a listener (one notice per new value), never from a
  /// watch: only `IdNoticeListener` (packages/id_ui) renders it.
  final IdError? reason;

  /// 0, or one more than the previous GuestSession's notice when the same
  /// non-null reason is reported again while the person is still a guest.
  final int notice;

  @override
  bool operator ==(Object other) =>
      other is GuestSession && other.reason == reason && other.notice == notice;

  @override
  int get hashCode => Object.hash(GuestSession, reason, notice);

  @override
  String toString() => notice == 0
      ? 'GuestSession(reason: $reason)'
      : 'GuestSession(reason: $reason, notice: $notice)';
}

/// Someone is signed in.
final class SignedInSession extends Session {
  const SignedInSession({
    required this.userId,
    required this.profile,
    this.email,
    this.isOperator = false,
    this.wards = const [],
  });

  /// `auth.users.id` (= `app_user.id`).
  final String userId;
  final String? email;

  /// The person's own profile in the registry.
  final ProfileState profile;

  /// A platform operator (`platform_staff.role = 'operator'`, spec §3.5):
  /// reviews profile requests.
  final bool isOperator;

  /// People this user manages (active `person_manager` rows), oldest first.
  final List<Ward> wards;

  SignedInSession copyWith({
    String? email,
    ProfileState? profile,
    bool? isOperator,
    List<Ward>? wards,
  }) => SignedInSession(
    userId: userId,
    email: email ?? this.email,
    profile: profile ?? this.profile,
    isOperator: isOperator ?? this.isOperator,
    wards: wards ?? this.wards,
  );

  @override
  bool operator ==(Object other) =>
      other is SignedInSession &&
      other.userId == userId &&
      other.email == email &&
      other.profile == profile &&
      other.isOperator == isOperator &&
      listEquals(other.wards, wards);

  @override
  int get hashCode =>
      Object.hash(userId, email, profile, isOperator, Object.hashAll(wards));

  @override
  String toString() =>
      'SignedInSession(userId: $userId, email: $email, profile: $profile, '
      'isOperator: $isOperator, wards: $wards)';
}

/// The signed-in person's own profile. Exactly one of the four.
///
/// Never [ProfileNone] when the read failed: that would push people into
/// registering duplicates. A failed read is [ProfileFailed].
@immutable
sealed class ProfileState {
  const ProfileState();
}

/// The profile is being read (right after sign-in, or on a retry).
final class ProfileLoading extends ProfileState {
  const ProfileLoading();

  @override
  bool operator ==(Object other) => other is ProfileLoading;

  @override
  int get hashCode => (ProfileLoading).hashCode;

  @override
  String toString() => 'ProfileLoading()';
}

/// Signed in without a profile («вошёл без профиля»): no `app_user` row, or
/// no person linked to it.
final class ProfileNone extends ProfileState {
  const ProfileNone({this.pendingClaim});

  /// This user's latest pending request to take over a managed profile
  /// (`profile_request`, kind `claim_profile`), if any.
  final PendingClaim? pendingClaim;

  @override
  bool operator ==(Object other) =>
      other is ProfileNone && other.pendingClaim == pendingClaim;

  @override
  int get hashCode => Object.hash(ProfileNone, pendingClaim);

  @override
  String toString() => 'ProfileNone(pendingClaim: $pendingClaim)';
}

/// Signed in with a profile («с профилем»).
final class ProfileLoaded extends ProfileState {
  const ProfileLoaded(this.profile);

  final Profile profile;

  @override
  bool operator ==(Object other) =>
      other is ProfileLoaded && other.profile == profile;

  @override
  int get hashCode => Object.hash(ProfileLoaded, profile);

  @override
  String toString() => 'ProfileLoaded($profile)';
}

/// The profile could not be read. Retry with [IdRepository.refresh].
final class ProfileFailed extends ProfileState {
  const ProfileFailed(this.error);

  final IdError error;

  @override
  bool operator ==(Object other) =>
      other is ProfileFailed && other.error == error;

  @override
  int get hashCode => Object.hash(ProfileFailed, error);

  @override
  String toString() => 'ProfileFailed($error)';
}

/// The person's own registry record (read via `person_full`).
@immutable
final class Profile {
  const Profile({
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

  /// The Nysana ID number, issued by the server (spec §3.3).
  final int nysanaNo;
  final PersonNames names;
  final PersonSex? sex;
  final String? country;

  /// A date without time (UTC midnight).
  final DateTime? birthDate;

  /// `person.is_minor_profile`: marked a child's profile by a guardian.
  final bool isMinorProfile;

  /// The public page `/p/KZ-…` is on: consent granted with
  /// `results_publication` (`set_publication_consent`).
  final bool isPublic;

  /// A child's profile by the server's rule (`nysana_private.is_minor`) on
  /// [today].
  bool isMinorOn(DateTime today) => minor.isMinorOn(
    birthDate: birthDate,
    isMinorProfile: isMinorProfile,
    today: today,
  );

  /// `KZ-NNNN`, as the server's `nysana_no_text`.
  String get nysanaNoText => formatNysanaNo(nysanaNo);

  @override
  bool operator ==(Object other) =>
      other is Profile &&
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

  @override
  String toString() => 'Profile($personId, $nysanaNoText, $names)';
}

/// A person this user manages (spec §3.2, «управляемый профиль»).
@immutable
final class Ward {
  const Ward({
    required this.personId,
    required this.nysanaNo,
    required this.names,
    required this.isMinor,
    required this.relation,
  });

  final String personId;
  final int nysanaNo;
  final PersonNames names;

  /// A child's profile by the server's rule (`nysana_private.is_minor`):
  /// under 18 today when the birth date is known, else the minor flag.
  final bool isMinor;
  final WardRelation relation;

  String get nysanaNoText => formatNysanaNo(nysanaNo);

  @override
  bool operator ==(Object other) =>
      other is Ward &&
      other.personId == personId &&
      other.nysanaNo == nysanaNo &&
      other.names == names &&
      other.isMinor == isMinor &&
      other.relation == relation;

  @override
  int get hashCode => Object.hash(personId, nysanaNo, names, isMinor, relation);

  @override
  String toString() =>
      'Ward($personId, $nysanaNoText, $relation, minor: $isMinor)';
}

/// `person_manager.relation`.
enum WardRelation { creator, parent, coach, organizer }

/// `person.sex`.
enum PersonSex { male, female }

/// A pending request to take over a managed profile.
@immutable
final class PendingClaim {
  const PendingClaim({
    required this.id,
    required this.personId,
    required this.createdAt,
  });

  final String id;

  /// The profile asked for.
  final String personId;
  final DateTime createdAt;

  @override
  bool operator ==(Object other) =>
      other is PendingClaim &&
      other.id == id &&
      other.personId == personId &&
      other.createdAt == createdAt;

  @override
  int get hashCode => Object.hash(id, personId, createdAt);

  @override
  String toString() => 'PendingClaim($id, person: $personId)';
}

/// One name form: family and given name, an optional patronymic.
@immutable
final class NameForm {
  const NameForm({
    required this.familyName,
    required this.givenName,
    this.patronymic,
  });

  final String familyName;
  final String givenName;
  final String? patronymic;

  @override
  bool operator ==(Object other) =>
      other is NameForm &&
      other.familyName == familyName &&
      other.givenName == givenName &&
      other.patronymic == patronymic;

  @override
  int get hashCode => Object.hash(familyName, givenName, patronymic);

  @override
  String toString() => 'NameForm($familyName, $givenName, $patronymic)';
}

/// `person.name_order`.
enum NameOrder { familyGiven, givenFamily }

/// A person's names (spec §3.4): kk and ru forms (`person_name`), the latin
/// name and the base fields of `person`.
@immutable
final class PersonNames {
  const PersonNames({
    required this.base,
    this.kk,
    this.ru,
    this.latin,
    this.order = NameOrder.familyGiven,
  });

  /// `person.family_name`, `given_name`, `patronymic`: the ru form when there
  /// is one, else kk, else latin (for imported records: as imported).
  final NameForm base;
  final NameForm? kk;
  final NameForm? ru;

  /// `person.latin_name` as stored: "Family Given".
  final String? latin;
  final NameOrder order;

  /// The name to show in [languageCode] (kk, ru, en), by the server's rule
  /// (`nysana_private.display_name`): the kk/ru form of that language; for en
  /// the latin name; else the base fields; else the latin name.
  String displayName(String languageCode) {
    final form = switch (languageCode) {
      'kk' => kk,
      'ru' => ru,
      _ => null,
    };
    final latinName = latin?.trim();
    return _join(form) ??
        (languageCode == 'en' && latinName != null && latinName.isNotEmpty
            ? latinName
            : null) ??
        _join(base) ??
        latinName ??
        '';
  }

  String? _join(NameForm? form) {
    if (form == null) return null;
    final parts = [
      for (final part
          in order == NameOrder.givenFamily
              ? [form.givenName, form.patronymic, form.familyName]
              : [form.familyName, form.givenName, form.patronymic])
        if (part != null && part.trim().isNotEmpty) part.trim(),
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  @override
  bool operator ==(Object other) =>
      other is PersonNames &&
      other.base == base &&
      other.kk == kk &&
      other.ru == ru &&
      other.latin == latin &&
      other.order == order;

  @override
  int get hashCode => Object.hash(base, kk, ru, latin, order);

  @override
  String toString() => 'PersonNames(kk: $kk, ru: $ru, latin: $latin)';
}

/// The text of a Nysana ID number, as the server's `nysana_no_text`: `KZ-`
/// and at least four digits.
String formatNysanaNo(int number) => 'KZ-${number.toString().padLeft(4, '0')}';
