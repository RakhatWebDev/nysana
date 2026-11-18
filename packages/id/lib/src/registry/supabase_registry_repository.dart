import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../session.dart';
import '../supabase_retry.dart';
import 'registry_error.dart';
import 'registry_error_mapping.dart';
import 'registry_repository.dart';
import 'registry_types.dart';

/// [RegistryRepository] over a [SupabaseClient]: the registry RPCs of
/// `20261117000100_nysana_id.sql` as the signed-in user, and the user's
/// `app_user.locale` (granted `insert(id, locale)` and `update(locale)`).
///
/// Takes a ready client, as `SupabaseIdBackend` does, and leaves it to its
/// owner. [onError] sees every raw error (for logs); nothing else does.
final class SupabaseRegistryRepository implements RegistryRepository {
  SupabaseRegistryRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  /// The user and locale last written. `find_person_candidates` builds
  /// `display_name` in `app_user.locale`, and a row the RPCs create
  /// defaults to kk, so the UI language goes there before a search.
  (String, String)? _written;

  @override
  Future<RegistryResult<List<PersonCandidate>>> findCandidates(
    PersonNamesInput names, {
    int? birthYear,
    required String languageCode,
  }) => _withLocale(languageCode, () async {
    final rows = await retried(
      () => _client.rpc<List<dynamic>>(
        'find_person_candidates',
        params: {'p_names': names.toJson(), 'p_birth_year': birthYear},
      ),
    );
    return RegistryOk(_candidates(rows));
  });

  @override
  Future<RegistryResult<RegisterOutcome>> registerSelf({
    required PersonNamesInput names,
    required DateTime birthDate,
    required PersonSex sex,
    required String country,
    required bool confirmNew,
    required String languageCode,
  }) => _withLocale(languageCode, () async {
    final body = await retried(
      () => _client.rpc<Map<String, dynamic>>(
        'register_self',
        params: {
          'p_names': names.toJson(),
          'p_birth_date': _date(birthDate),
          'p_sex': switch (sex) {
            PersonSex.male => 'm',
            PersonSex.female => 'f',
          },
          'p_country': country,
          'p_confirm_new': confirmNew,
        },
      ),
    );
    return switch (body) {
      {
        'status': 'created',
        'person_id': final String personId,
        'nysana_no': final num nysanaNo,
        'nysana_no_text': final String nysanaNoText,
      } =>
        RegistryOk(
          Registered(
            personId: personId,
            nysanaNo: nysanaNo.toInt(),
            nysanaNoText: nysanaNoText,
          ),
        ),
      {'status': 'candidates', 'candidates': final List<dynamic> rows} =>
        RegistryOk(CandidatesFound(_candidates(rows))),
      _ => throw const FormatException('register_self: unexpected response'),
    };
  });

  @override
  Future<RegistryResult<String>> requestProfile(
    String personId, {
    String? note,
  }) => _guard(() async {
    if (_userId == null) {
      return const RegistryFailed(RegistryError.notAuthorized);
    }
    final trimmed = note?.trim();
    final id = await retried(
      () => _client.rpc<String>(
        'request_profile',
        params: {
          'p_person': personId,
          'p_note': trimmed == null || trimmed.isEmpty ? null : trimmed,
        },
      ),
    );
    return RegistryOk(id);
  });

  @override
  Future<RegistryResult<void>> setLocale(String languageCode) => _guard(
    () async {
      final uid = _userId;
      if (uid == null) return const RegistryFailed(RegistryError.notAuthorized);
      return _writeLocale(uid, languageCode);
    },
  );

  String? get _userId => _client.auth.currentUser?.id;

  /// [command] as the signed-in user, after writing [languageCode] when it
  /// is not the value last written for that user.
  Future<RegistryResult<T>> _withLocale<T>(
    String languageCode,
    Future<RegistryResult<T>> Function() command,
  ) => _guard(() async {
    final uid = _userId;
    if (uid == null) return RegistryFailed<T>(RegistryError.notAuthorized);
    if (_written != (uid, languageCode)) {
      if (await _writeLocale(uid, languageCode) case RegistryFailed(
        :final error,
      )) {
        return RegistryFailed<T>(error);
      }
    }
    return command();
  });

  /// Two column-safe calls: insert the row when there is none, then set the
  /// locale. Never sends `person_id`, never deletes.
  Future<RegistryResult<void>> _writeLocale(String uid, String code) async {
    try {
      await retried<void>(
        () => _client
            .from('app_user')
            .upsert(
              {'id': uid, 'locale': code},
              onConflict: 'id',
              ignoreDuplicates: true,
            ),
      );
      await retried<void>(
        () => _client.from('app_user').update({'locale': code}).eq('id', uid),
      );
    } catch (e, st) {
      _written = null;
      return _failed(e, st);
    }
    _written = (uid, code);
    return const RegistryOk<void>(null);
  }

  Future<RegistryResult<T>> _guard<T>(
    Future<RegistryResult<T>> Function() body,
  ) async {
    try {
      return await body();
    } catch (e, st) {
      return _failed(e, st);
    }
  }

  RegistryFailed<T> _failed<T>(Object error, StackTrace stackTrace) {
    _onError?.call(error, stackTrace);
    return RegistryFailed<T>(registryErrorOf(error));
  }
}

/// `find_person_candidates` rows, in the server's order (by number).
List<PersonCandidate> _candidates(List<dynamic> rows) => [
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

/// `YYYY-MM-DD` from the date's own fields: never shifted to UTC.
String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
