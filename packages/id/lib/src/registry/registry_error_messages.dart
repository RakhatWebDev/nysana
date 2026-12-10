import '../../l10n/generated/nysana_id_localizations.dart';
import 'registry_error.dart';

/// The text the person sees for a [RegistryError], in kk, ru or en.
extension RegistryErrorMessages on NysanaIdLocalizations {
  String registryMessage(RegistryError error) => switch (error) {
    RegistryError.namesRequired => registryErrorNamesRequired,
    RegistryError.namesInvalid => registryErrorNamesInvalid,
    RegistryError.birthDateRequired => registryErrorBirthDateRequired,
    RegistryError.alreadyRegistered => registryErrorAlreadyRegistered,
    RegistryError.minorRequiresGuardian => registryErrorMinorRequiresGuardian,
    RegistryError.profileOwned => registryErrorProfileOwned,
    RegistryError.requestPending => registryErrorRequestPending,
    RegistryError.unknownPerson => registryErrorUnknownPerson,
    RegistryError.guardianConsentRequired =>
      registryErrorGuardianConsentRequired,
    RegistryError.relationInvalid => registryErrorRelationInvalid,
    RegistryError.minorBirthDateLocked => registryErrorMinorBirthDateLocked,
    RegistryError.claimCodeInvalid => registryErrorClaimCodeInvalid,
    RegistryError.claimCodeUsed => registryErrorClaimCodeUsed,
    RegistryError.adultClaimsSelf => registryErrorAdultClaimsSelf,
    RegistryError.notAuthorized => registryErrorNotAuthorized,
    RegistryError.network => registryErrorNetwork,
    RegistryError.unknown => registryErrorUnknown,
  };
}
