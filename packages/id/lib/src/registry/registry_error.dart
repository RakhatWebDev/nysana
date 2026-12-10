import 'package:flutter/foundation.dart';

/// Why a registry call failed: the keys the Nysana ID RPCs raise
/// (`20261117000100_nysana_id.sql`), plus [network] and [unknown]. Carries
/// no message text; the person sees
/// `NysanaIdLocalizations.registryMessage(error)`.
///
/// Line B puts its operator calls in a separate interface in new files under
/// `packages/id/lib/src/operator/…`, and never adds members to
/// `RegistryRepository` or `RegistryError`.
enum RegistryError {
  /// No form has both a family and a given name (`names_required`).
  namesRequired,

  /// A name is malformed (`names_invalid`).
  namesInvalid,

  /// `birth_date_required`.
  birthDateRequired,

  /// The caller already has a profile (`already_registered`).
  alreadyRegistered,

  /// Under 18: a parent or guardian creates the profile
  /// (`minor_requires_guardian`).
  minorRequiresGuardian,

  /// The record already belongs to an account (`profile_owned`).
  profileOwned,

  /// A request for this record is already pending (`request_pending`).
  requestPending,

  /// The record is gone: merged or anonymised (`unknown_person`).
  unknownPerson,

  /// A child's profile needs the guardian's consent mark
  /// (`guardian_consent_required`).
  guardianConsentRequired,

  /// `relation_invalid`.
  relationInvalid,

  /// Only a platform administrator changes a child's birth date
  /// (`minor_birth_date_locked`).
  minorBirthDateLocked,

  /// The claim code from the accreditation sheet is not known or was
  /// replaced by a new one (`claim_code_invalid`).
  claimCodeInvalid,

  /// The claim code was already used (`claim_code_used`).
  claimCodeUsed,

  /// An adult's profile is taken only by the person themselves
  /// (`adult_claims_self`).
  adultClaimsSelf,

  /// Not signed in, or not allowed (`not_authorized`, SQLSTATE 42501).
  notAuthorized,

  /// The server could not be reached.
  network,

  /// Anything else, including an unexpected response.
  unknown,
}

/// The outcome of a `RegistryRepository` call: [RegistryOk] or
/// [RegistryFailed]. Calls never throw.
@immutable
sealed class RegistryResult<T> {
  const RegistryResult();
}

/// Success, with the call's [value].
final class RegistryOk<T> extends RegistryResult<T> {
  const RegistryOk(this.value);

  final T value;

  @override
  bool operator ==(Object other) =>
      other is RegistryOk<Object?> && other.value == value;

  @override
  int get hashCode => Object.hash('RegistryOk', value);

  @override
  String toString() => 'RegistryOk($value)';
}

/// Failure, with the [error] to show.
final class RegistryFailed<T> extends RegistryResult<T> {
  const RegistryFailed(this.error);

  final RegistryError error;

  @override
  bool operator ==(Object other) =>
      other is RegistryFailed<Object?> && other.error == error;

  @override
  int get hashCode => Object.hash('RegistryFailed', error);

  @override
  String toString() => 'RegistryFailed($error)';
}
