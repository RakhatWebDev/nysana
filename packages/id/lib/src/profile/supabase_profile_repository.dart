import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../backend_id_repository.dart' show profileOf;
import '../person_row.dart';
import '../registry/registry_error.dart';
import '../registry/registry_error_mapping.dart';
import '../registry/registry_json.dart';
import '../registry/registry_types.dart';
import '../session.dart';
import '../supabase_retry.dart';
import 'claim_types.dart';
import 'profile_repository.dart';
import 'profile_types.dart';

/// [ProfileRepository] over a [SupabaseClient]: `person_public` (open to
/// guests), `person_full` with `person_name`, and the RPCs
/// `update_person`, `set_publication_consent` and `create_managed_person`.
///
/// Takes a ready client and leaves it to its owner. [onError] sees every
/// raw error (for logs); nothing else does.
final class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(
    SupabaseClient client, {
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _client = client,
       _onError = onError;

  final SupabaseClient _client;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  @override
  Future<RegistryResult<PublicPerson?>> publicPerson(int nysanaNo) =>
      _guard(() async {
        final row = await retried(
          () => _client
              .from('person_public')
              .select(
                'nysana_no, nysana_no_text, display_name_kk, '
                'display_name_ru, display_name_en, country, is_minor',
              )
              .eq('nysana_no', nysanaNo)
              .maybeSingle(),
        );
        return RegistryOk(row == null ? null : _publicPerson(row));
      });

  @override
  Future<RegistryResult<Profile>> person(String personId) =>
      _signedIn(() async {
        final row = await retried(
          () => _client.rpc<Map<String, dynamic>>(
            'person_full',
            params: {'p_id': personId},
          ),
        );
        final names = await retried(
          () => _client
              .from('person_name')
              .select('person_id, locale, family_name, given_name, patronymic')
              .eq('person_id', personId),
        );
        return RegistryOk(profileOf(personRecordOf(row, names)));
      });

  @override
  Future<RegistryResult<void>> updatePerson(
    String personId, {
    NamesPatch? names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    bool guardianConsent = false,
  }) => _signedIn(() async {
    await retried<void>(
      () => _client.rpc<void>(
        'update_person',
        params: {
          'p_person': personId,
          if (names != null && !names.isEmpty) 'p_names': names.toJson(),
          if (birthDate != null) 'p_birth_date': isoDate(birthDate),
          if (sex != null) 'p_sex': _sex(sex),
          'p_country': ?country,
          if (guardianConsent) 'p_guardian_consent': true,
        },
      ),
    );
    return const RegistryOk<void>(null);
  });

  @override
  Future<RegistryResult<String>> issueHandoverCode(String personId) =>
      _signedIn(() async {
        final code = await _client.rpc<String>(
          'manager_issue_handover_code',
          params: {'p_person': personId},
        );
        return RegistryOk<String>(code);
      });

  @override
  Future<RegistryResult<void>> setPublic(String personId, bool published) =>
      _signedIn(() async {
        await retried<void>(
          () => _client.rpc<void>(
            'set_publication_consent',
            params: {'p_person': personId, 'p_granted': published},
          ),
        );
        return const RegistryOk<void>(null);
      });

  @override
  Future<RegistryResult<RegisterOutcome>> createManagedPerson({
    required PersonNamesInput names,
    DateTime? birthDate,
    PersonSex? sex,
    String? country,
    required WardRelation relation,
    bool isMinor = false,
    bool guardianConsent = false,
    required bool confirmNew,
  }) => _signedIn(() async {
    final body = await retried(
      () => _client.rpc<Map<String, dynamic>>(
        'create_managed_person',
        params: {
          'p_names': names.toJson(),
          'p_birth_date': birthDate == null ? null : isoDate(birthDate),
          'p_sex': sex == null ? null : _sex(sex),
          'p_country': country,
          'p_relation': relation.name,
          'p_is_minor': isMinor,
          'p_guardian_consent': guardianConsent,
          'p_confirm_new': confirmNew,
        },
      ),
    );
    return RegistryOk(registerOutcomeOf(body, 'create_managed_person'));
  });

  @override
  Future<RegistryResult<ClaimPreview>> claimPreview(
    String code, {
    required String locale,
  }) => _signedIn(() async {
    final body = await retried(
      () => _client.rpc<Map<String, dynamic>>(
        'claim_code_preview',
        params: {'p_code': normalizeClaimCode(code), 'p_locale': locale},
      ),
    );
    return RegistryOk(
      ClaimPreview(
        personId: body['person_id'] as String,
        nysanaNoText: body['nysana_no_text'] as String,
        displayName: body['display_name'] as String? ?? '',
        isMinor: body['is_minor'] as bool? ?? false,
        status: switch (body['status']) {
          'mine' => ClaimCodeStatus.mine,
          'used' => ClaimCodeStatus.used,
          'owned' => ClaimCodeStatus.owned,
          _ => ClaimCodeStatus.available,
        },
      ),
    );
  });

  @override
  Future<RegistryResult<String>> claimWithCode(String code, ClaimAs as) =>
      _signedIn(() async {
        // Not retried: a lost answer after a write would read as "used".
        final body = await _client.rpc<Map<String, dynamic>>(
          'claim_profile_with_code',
          params: {'p_code': normalizeClaimCode(code), 'p_as': as.wire},
        );
        return RegistryOk(body['person_id'] as String);
      });

  /// [command] only with a signed-in user; otherwise
  /// [RegistryError.notAuthorized] and nothing is sent.
  Future<RegistryResult<T>> _signedIn<T>(
    Future<RegistryResult<T>> Function() command,
  ) => _guard(() async {
    if (_client.auth.currentUser == null) {
      return RegistryFailed<T>(RegistryError.notAuthorized);
    }
    return command();
  });

  Future<RegistryResult<T>> _guard<T>(
    Future<RegistryResult<T>> Function() body,
  ) async {
    try {
      return await body();
    } catch (e, st) {
      _onError?.call(e, st);
      return RegistryFailed<T>(registryErrorOf(e));
    }
  }
}

String _sex(PersonSex sex) => switch (sex) {
  PersonSex.male => 'm',
  PersonSex.female => 'f',
};

PublicPerson _publicPerson(Map<String, dynamic> row) => PublicPerson(
  nysanaNo: (row['nysana_no'] as num).toInt(),
  nysanaNoText: row['nysana_no_text'] as String,
  displayNameKk: row['display_name_kk'] as String? ?? '',
  displayNameRu: row['display_name_ru'] as String? ?? '',
  displayNameEn: row['display_name_en'] as String? ?? '',
  country: row['country'] as String?,
  isMinor: row['is_minor'] as bool? ?? false,
);
