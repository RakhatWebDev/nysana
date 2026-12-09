import 'id_backend.dart';
import 'session.dart';

// A `person_full` row and its `person_name` rows as a [PersonRecord]: the
// one reader for SupabaseIdBackend and SupabaseProfileRepository. Not
// exported.

/// Whether a `person` row's consent puts it on `person_public`: the
/// server's `nysana_private.name_published` (granted, with
/// `results_publication`).
bool isPublicConsent(Map<String, dynamic> p) =>
    p['consent_status'] == 'granted' &&
    (p['consent_scope'] as List<dynamic>? ?? const []).contains(
      'results_publication',
    );

PersonRecord personRecordOf(
  Map<String, dynamic> p,
  List<Map<String, dynamic>> names,
) {
  NameForm? form(String locale) {
    for (final n in names) {
      if (n['locale'] == locale) {
        return NameForm(
          familyName: n['family_name'] as String,
          givenName: n['given_name'] as String,
          patronymic: n['patronymic'] as String?,
        );
      }
    }
    return null;
  }

  final birthDate = p['birth_date'] as String?;
  return PersonRecord(
    personId: p['id'] as String,
    nysanaNo: (p['nysana_no'] as num).toInt(),
    names: PersonNames(
      base: NameForm(
        familyName: p['family_name'] as String,
        givenName: p['given_name'] as String,
        patronymic: p['patronymic'] as String?,
      ),
      kk: form('kk'),
      ru: form('ru'),
      latin: p['latin_name'] as String?,
      order: p['name_order'] == 'given_family'
          ? NameOrder.givenFamily
          : NameOrder.familyGiven,
    ),
    sex: switch (p['sex']) {
      'm' => PersonSex.male,
      'f' => PersonSex.female,
      _ => null,
    },
    country: p['country'] as String?,
    birthDate: birthDate == null ? null : _date(birthDate),
    isMinorProfile: p['is_minor_profile'] as bool? ?? false,
    isPublic: isPublicConsent(p),
  );
}

DateTime _date(String iso) {
  final d = DateTime.parse(iso);
  return DateTime.utc(d.year, d.month, d.day);
}
