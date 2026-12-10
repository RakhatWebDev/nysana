import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// PostgREST can reject a token GoTrue has just issued as "JWT issued at
/// future" (PGRST303). On the local stack, one of three parallel reads with
/// the same fresh token failed so, and the same request a moment later
/// passed. Such a read is retried once.
Future<T> retried<T>(Future<T> Function() read) async {
  try {
    return await read();
  } on PostgrestException catch (e) {
    if (!issuedAtFuture(e)) rethrow;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return read();
  }
}

/// `maybeSingle()` reports a PostgREST error as code 401 with the raw JSON
/// body as the message.
bool issuedAtFuture(PostgrestException e) =>
    e.code == 'PGRST303' || e.message.contains('"PGRST303"');
