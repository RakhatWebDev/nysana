import 'registry_types.dart';

// JSON of the registry RPCs, shared by SupabaseRegistryRepository and
// SupabaseProfileRepository. Not exported.

/// `find_person_candidates` rows (and the `candidates` of a
/// `register_self`/`create_managed_person` answer), in the server's order.
List<PersonCandidate> candidatesOf(List<dynamic> rows) => [
  for (final row in rows) _candidate(row as Map<String, dynamic>),
];

PersonCandidate _candidate(Map<String, dynamic> row) => PersonCandidate(
  personId: row['person_id'] as String,
  nysanaNoText: row['nysana_no_text'] as String,
  displayName: row['display_name'] as String? ?? '',
  birthYear: (row['birth_year'] as num?)?.toInt(),
  country: row['country'] as String?,
  hasOwner: row['has_owner'] as bool,
);

/// The answer of `register_self` or `create_managed_person` ([rpc] names
/// it in the error of an unexpected one).
RegisterOutcome registerOutcomeOf(Map<String, dynamic> body, String rpc) =>
    switch (body) {
      {
        'status': 'created',
        'person_id': final String personId,
        'nysana_no': final num nysanaNo,
        'nysana_no_text': final String nysanaNoText,
      } =>
        Registered(
          personId: personId,
          nysanaNo: nysanaNo.toInt(),
          nysanaNoText: nysanaNoText,
        ),
      {'status': 'candidates', 'candidates': final List<dynamic> rows} =>
        CandidatesFound(candidatesOf(rows)),
      _ => throw FormatException('$rpc: unexpected response'),
    };

/// `YYYY-MM-DD` from the date's own fields: never shifted to UTC.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
