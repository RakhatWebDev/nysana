import 'package:flutter/widgets.dart';
import 'package:nysana_id/nysana_id.dart';

import '../../l10n/generated/nysana_app_localizations.dart';

/// The UI language: kk, ru or en.
String languageOf(BuildContext context) =>
    Localizations.localeOf(context).languageCode;

/// `01.05.1990`: a date's own day, month and year.
String formatDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.'
    '${d.month.toString().padLeft(2, '0')}.'
    '${d.year.toString().padLeft(4, '0')}';

/// A date typed as `DD.MM.YYYY` (also with `/` or `-`), or null when it is
/// not a real date or lies in the future.
DateTime? parseDate(String text, {DateTime? today}) {
  final m = RegExp(
    r'^\s*(\d{1,2})[./-](\d{1,2})[./-](\d{4})\s*$',
  ).firstMatch(text);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final year = int.parse(m.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  final now = today ?? DateTime.now();
  if (year < 1900 || date.isAfter(DateTime(now.year, now.month, now.day))) {
    return null;
  }
  return date;
}

/// An ISO alpha-2 country code typed in any case, or null.
String? parseCountry(String text) {
  final code = text.trim().toUpperCase();
  return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : null;
}

/// One name form as a line: family, given, patronymic.
String? formLine(NameForm? form) {
  if (form == null) return null;
  final parts = [
    form.familyName,
    form.givenName,
    form.patronymic ?? '',
  ].map((p) => p.trim()).where((p) => p.isNotEmpty);
  return parts.isEmpty ? null : parts.join(' ');
}

/// The latin form of [names]: `latin_name` is stored as "Family Given".
NameForm? latinForm(PersonNames names) {
  final latin = names.latin?.trim() ?? '';
  if (latin.isEmpty) return null;
  final space = latin.indexOf(' ');
  return space < 0
      ? NameForm(familyName: latin, givenName: '')
      : NameForm(
          familyName: latin.substring(0, space),
          givenName: latin.substring(space + 1).trim(),
        );
}

String sexText(NysanaAppLocalizations l10n, PersonSex sex) => switch (sex) {
  PersonSex.male => l10n.profileSexMale,
  PersonSex.female => l10n.profileSexFemale,
};

String relationText(NysanaAppLocalizations l10n, WardRelation r) => switch (r) {
  WardRelation.parent => l10n.wardRelationParent,
  WardRelation.coach => l10n.wardRelationCoach,
  WardRelation.organizer => l10n.wardRelationOrganizer,
  WardRelation.creator => l10n.wardRelationCreator,
};
