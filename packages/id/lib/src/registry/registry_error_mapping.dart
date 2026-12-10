import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../error_mapping.dart';
import '../id_error.dart';
import 'registry_error.dart';

/// Maps a raw error of a registry call to a [RegistryError]. The error's
/// message is dropped.
///
/// A PostgREST error maps by its message, the key the migration raises;
/// failing that, SQLSTATE 42501 is [RegistryError.notAuthorized]. A missing
/// connection is [RegistryError.network] by [idErrorOf]'s rules.
RegistryError registryErrorOf(Object error) => switch (error) {
  PostgrestException(:final message, :final code) =>
    _raised[message] ??
        (code == '42501' ? RegistryError.notAuthorized : RegistryError.unknown),
  _ when idErrorOf(error) == IdError.network => RegistryError.network,
  _ => RegistryError.unknown,
};

/// The keys `20261117000100_nysana_id.sql` raises to the person. The
/// operator-only ones (`request_not_pending`, `profile_conflict`, …) are
/// apps/admin's.
const _raised = <String, RegistryError>{
  'names_required': RegistryError.namesRequired,
  'names_invalid': RegistryError.namesInvalid,
  'birth_date_required': RegistryError.birthDateRequired,
  'already_registered': RegistryError.alreadyRegistered,
  'minor_requires_guardian': RegistryError.minorRequiresGuardian,
  'profile_owned': RegistryError.profileOwned,
  'request_pending': RegistryError.requestPending,
  'unknown_person': RegistryError.unknownPerson,
  'guardian_consent_required': RegistryError.guardianConsentRequired,
  'relation_invalid': RegistryError.relationInvalid,
  'minor_birth_date_locked': RegistryError.minorBirthDateLocked,
  'not_authorized': RegistryError.notAuthorized,
  'claim_code_invalid': RegistryError.claimCodeInvalid,
  'claim_code_used': RegistryError.claimCodeUsed,
  'adult_claims_self': RegistryError.adultClaimsSelf,
};
