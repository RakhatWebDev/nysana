import 'package:nysana_id/nysana_id.dart';

import '../../../l10n/generated/nysana_app_localizations.dart';

/// The names typed in [languageCode]'s form: kk and ru their own forms, en
/// the latin name (which has no patronymic).
PersonNamesInput namesInput(
  String languageCode, {
  required String family,
  required String given,
  String? patronymic,
}) {
  final form = NameForm(
    familyName: family.trim(),
    givenName: given.trim(),
    patronymic: patronymic == null || patronymic.trim().isEmpty
        ? null
        : patronymic.trim(),
  );
  return switch (languageCode) {
    'kk' => PersonNamesInput(kk: form),
    'ru' => PersonNamesInput(ru: form),
    _ => PersonNamesInput(
      latin: NameForm(familyName: form.familyName, givenName: form.givenName),
    ),
  };
}

/// A four-digit year from 1900 to [today]'s, or null.
int? parseBirthYear(String text, DateTime today) {
  final trimmed = text.trim();
  if (!RegExp(r'^\d{4}$').hasMatch(trimmed)) return null;
  final year = int.parse(trimmed);
  return year < 1900 || year > today.year ? null : year;
}

/// `ДД.ММ.ГГГГ` (day and month may have one digit) as a date without time,
/// or null when it is not a real date from 1900 up to [today].
DateTime? parseBirthDate(String text, DateTime today) {
  final match = RegExp(
    r'^(\d{1,2})\.(\d{1,2})\.(\d{4})$',
  ).firstMatch(text.trim());
  if (match == null) return null;
  final day = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  final date = DateTime(year, month, day);
  // DateTime rolls 31.02 over to March: such a date is not real.
  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }
  final todayDate = DateTime(today.year, today.month, today.day);
  if (year < 1900 || date.isAfter(todayDate)) return null;
  return date;
}

/// The countries offered at registration (ISO alpha-2), Kazakhstan first.
const kOnboardingCountries = ['KZ', 'KG', 'UZ', 'RU', 'MN', 'CN', 'TR'];

/// The names of [kOnboardingCountries] in the UI language.
Map<String, String> countryNames(NysanaAppLocalizations l10n) => {
  'KZ': l10n.onboardingCountryKZ,
  'KG': l10n.onboardingCountryKG,
  'UZ': l10n.onboardingCountryUZ,
  'RU': l10n.onboardingCountryRU,
  'MN': l10n.onboardingCountryMN,
  'CN': l10n.onboardingCountryCN,
  'TR': l10n.onboardingCountryTR,
};
