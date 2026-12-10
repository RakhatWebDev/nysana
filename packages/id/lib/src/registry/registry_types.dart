import 'package:flutter/foundation.dart';

import '../session.dart';

/// The name forms a person enters (platform spec §3.4), as the registry
/// RPCs take them in `p_names`.
///
/// The UI's en is [latin]: there is no en form.
@immutable
final class PersonNamesInput {
  const PersonNamesInput({this.kk, this.ru, this.latin});

  final NameForm? kk;
  final NameForm? ru;

  /// The latin name. It has no patronymic: one set here is never sent.
  final NameForm? latin;

  /// `{kk?, ru?, latin?}`, each `{family_name?, given_name?, patronymic?}`,
  /// in that order. Values are trimmed; blank values and forms with no
  /// value are left out. A half-filled form is still sent: the server
  /// answers `names_required`.
  Map<String, Object?> toJson() => {
    for (final (key, form) in [('kk', kk), ('ru', ru), ('latin', latin)])
      key: ?_formJson(form, patronymic: key != 'latin'),
  };

  @override
  bool operator ==(Object other) =>
      other is PersonNamesInput &&
      other.kk == kk &&
      other.ru == ru &&
      other.latin == latin;

  @override
  int get hashCode => Object.hash(kk, ru, latin);

  @override
  String toString() => 'PersonNamesInput(kk: $kk, ru: $ru, latin: $latin)';
}

Map<String, Object?>? _formJson(NameForm? form, {required bool patronymic}) {
  if (form == null) return null;
  final json = <String, Object?>{
    for (final (key, value) in [
      ('family_name', form.familyName),
      ('given_name', form.givenName),
      if (patronymic) ('patronymic', form.patronymic),
    ])
      key: ?_trimmed(value),
  };
  return json.isEmpty ? null : json;
}

/// The trimmed value, or null when it is blank.
String? _trimmed(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// A registry record that may be the person (`find_person_candidates`):
/// limited fields only.
@immutable
final class PersonCandidate {
  const PersonCandidate({
    required this.personId,
    required this.nysanaNoText,
    required this.displayName,
    this.birthYear,
    this.country,
    required this.hasOwner,
  });

  final String personId;

  /// `KZ-NNNN`.
  final String nysanaNoText;

  /// The name in the caller's `app_user.locale` (the server's
  /// `display_name` rule); empty when the record has none.
  final String displayName;

  /// Null for a child's record (hidden by the server) or when unknown.
  final int? birthYear;

  /// Null for a child's record (hidden by the server) or when unknown.
  final String? country;

  /// Whether an account already holds the record. Only an ownerless one
  /// can be asked for («Это я»).
  final bool hasOwner;

  @override
  bool operator ==(Object other) =>
      other is PersonCandidate &&
      other.personId == personId &&
      other.nysanaNoText == nysanaNoText &&
      other.displayName == displayName &&
      other.birthYear == birthYear &&
      other.country == country &&
      other.hasOwner == hasOwner;

  @override
  int get hashCode => Object.hash(
    personId,
    nysanaNoText,
    displayName,
    birthYear,
    country,
    hasOwner,
  );

  @override
  String toString() =>
      'PersonCandidate($personId, $nysanaNoText, $displayName, '
      'birthYear: $birthYear, country: $country, hasOwner: $hasOwner)';
}

/// What `register_self` did.
@immutable
sealed class RegisterOutcome {
  const RegisterOutcome();
}

/// A new registry record linked to the caller, with its Nysana ID number.
final class Registered extends RegisterOutcome {
  const Registered({
    required this.personId,
    required this.nysanaNo,
    required this.nysanaNoText,
  });

  final String personId;

  /// Issued by the server (spec §3.3).
  final int nysanaNo;

  /// `KZ-NNNN`.
  final String nysanaNoText;

  @override
  bool operator ==(Object other) =>
      other is Registered &&
      other.personId == personId &&
      other.nysanaNo == nysanaNo &&
      other.nysanaNoText == nysanaNoText;

  @override
  int get hashCode => Object.hash(personId, nysanaNo, nysanaNoText);

  @override
  String toString() => 'Registered($personId, $nysanaNoText)';
}

/// Nothing was created: the server found similar records. Show them, then
/// call again with `confirmNew: true` if none is the person.
final class CandidatesFound extends RegisterOutcome {
  const CandidatesFound(this.candidates);

  final List<PersonCandidate> candidates;

  @override
  bool operator ==(Object other) =>
      other is CandidatesFound && listEquals(other.candidates, candidates);

  @override
  int get hashCode => Object.hashAll(candidates);

  @override
  String toString() => 'CandidatesFound($candidates)';
}
