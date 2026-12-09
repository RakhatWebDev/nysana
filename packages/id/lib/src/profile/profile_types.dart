import 'package:flutter/foundation.dart';

import '../registry/registry_types.dart';
import '../session.dart';

/// A change to a person's name forms for `update_person` (`p_names`): only
/// the forms named here change, so editing the ru form never touches kk or
/// the latin name (plan of stage 1, task 6).
///
/// A form set to null in [forms] is removed; the server keeps at least one
/// complete form (`names_required`).
@immutable
final class NamesPatch {
  const NamesPatch(this.forms);

  /// `kk`, `ru` or `latin` → the new form, or null to remove it.
  final Map<NameLocale, NameForm?> forms;

  bool get isEmpty => forms.isEmpty;

  /// `{kk?, ru?, latin?}`: each named form as `{family_name, given_name,
  /// patronymic?}` (trimmed; latin without a patronymic), or JSON null.
  Map<String, Object?> toJson() => {
    for (final MapEntry(:key, :value) in forms.entries)
      key.name: value == null
          ? null
          : PersonNamesInput(
              kk: key == NameLocale.kk ? value : null,
              ru: key == NameLocale.ru ? value : null,
              latin: key == NameLocale.latin ? value : null,
            ).toJson()[key.name],
  };

  @override
  bool operator ==(Object other) =>
      other is NamesPatch && mapEquals(other.forms, forms);

  @override
  int get hashCode =>
      Object.hashAll(forms.entries.map((e) => Object.hash(e.key, e.value)));

  @override
  String toString() => 'NamesPatch($forms)';
}

/// The three name forms (platform spec §3.4).
enum NameLocale { kk, ru, latin }

/// A person on the public registry view (`person_public`): what a guest
/// may see. No birth date, sex or identifiers; a child's profile has no
/// country.
@immutable
final class PublicPerson {
  const PublicPerson({
    required this.nysanaNo,
    required this.nysanaNoText,
    required this.displayNameKk,
    required this.displayNameRu,
    required this.displayNameEn,
    this.country,
    required this.isMinor,
  });

  final int nysanaNo;

  /// `KZ-NNNN`.
  final String nysanaNoText;
  final String displayNameKk;
  final String displayNameRu;
  final String displayNameEn;

  /// ISO alpha-2; null for a child's profile or when unknown.
  final String? country;
  final bool isMinor;

  /// The name in [languageCode] (kk, ru, en), falling back to any name.
  String displayName(String languageCode) {
    final preferred = switch (languageCode) {
      'kk' => displayNameKk,
      'ru' => displayNameRu,
      _ => displayNameEn,
    };
    if (preferred.trim().isNotEmpty) return preferred;
    for (final name in [displayNameRu, displayNameKk, displayNameEn]) {
      if (name.trim().isNotEmpty) return name;
    }
    return '';
  }

  @override
  bool operator ==(Object other) =>
      other is PublicPerson &&
      other.nysanaNo == nysanaNo &&
      other.nysanaNoText == nysanaNoText &&
      other.displayNameKk == displayNameKk &&
      other.displayNameRu == displayNameRu &&
      other.displayNameEn == displayNameEn &&
      other.country == country &&
      other.isMinor == isMinor;

  @override
  int get hashCode => Object.hash(
    nysanaNo,
    nysanaNoText,
    displayNameKk,
    displayNameRu,
    displayNameEn,
    country,
    isMinor,
  );

  @override
  String toString() => 'PublicPerson($nysanaNoText)';
}
