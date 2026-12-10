import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// The nonce of Google sign-in: Google puts [hashed] into the ID token, and
/// Supabase's `signInWithIdToken(nonce: raw)` checks that sha256([raw]) is
/// that value. A token caught on the way cannot be replayed into another
/// app session without [raw], which never leaves this one.
///
/// google_sign_in takes the nonce in `initialize`, once per app run, so one
/// nonce serves every sign-in of the run.
@immutable
final class GoogleNonce {
  GoogleNonce(this.raw) : hashed = sha256.convert(utf8.encode(raw)).toString();

  /// 32 random bytes from [Random.secure], base64url without padding.
  factory GoogleNonce.generate([Random? random]) {
    final r = random ?? Random.secure();
    final bytes = List<int>.generate(32, (_) => r.nextInt(256));
    return GoogleNonce(base64UrlEncode(bytes).replaceAll('=', ''));
  }

  /// Goes to Supabase.
  final String raw;

  /// Goes to Google (lowercase hex sha256 of [raw]).
  final String hashed;

  @override
  String toString() => 'GoogleNonce(…)';
}
