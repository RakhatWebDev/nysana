/// Nysana ID (platform spec §3): sign-in by email code and Google over
/// Supabase Auth, the signed-in [Session] with its profile, wards and
/// operator flag, and the Riverpod providers the apps use.
library;

export 'src/backend_id_repository.dart';
export 'src/id_backend.dart';
export 'src/id_error.dart';
export 'src/id_repository.dart';
export 'src/session.dart';
