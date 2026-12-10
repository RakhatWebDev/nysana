/// Nysana ID (platform spec §3): sign-in by email code and Google over
/// Supabase Auth, the signed-in [Session] with its profile, wards and
/// operator flag, and the Riverpod providers the apps use.
library;

export 'l10n/generated/nysana_id_localizations.dart';
export 'src/backend_id_repository.dart' hide profileOf;
export 'src/google/android_google_auth_adapter.dart';
export 'src/google/google_auth_adapter.dart';
export 'src/google/google_nonce.dart';
export 'src/google/google_rendered_button.dart';
export 'src/google/web_google_auth_adapter.dart';
export 'src/id_backend.dart';
export 'src/id_error.dart';
export 'src/id_error_messages.dart';
export 'src/id_repository.dart';
export 'src/minor.dart' show isMinorToday;
export 'src/providers.dart';
export 'src/profile/claim_types.dart';
export 'src/profile/profile_repository.dart';
export 'src/profile/profile_types.dart';
export 'src/profile/supabase_profile_repository.dart';
export 'src/profile/unconfigured_profile_repository.dart';
export 'src/registry/registry_error.dart';
export 'src/registry/registry_error_messages.dart';
export 'src/registry/registry_repository.dart';
export 'src/registry/registry_types.dart';
export 'src/registry/supabase_registry_repository.dart';
export 'src/registry/unconfigured_registry_repository.dart';
export 'src/session.dart';
export 'src/supabase_id_backend.dart';
export 'src/ui/id_notice_listener.dart';
export 'src/ui/sign_in_panel.dart';
export 'src/unconfigured_id_repository.dart';
