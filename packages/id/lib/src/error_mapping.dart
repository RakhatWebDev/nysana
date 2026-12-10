import 'dart:async';

import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, AuthRetryableFetchException;

import 'id_error.dart';
import 'io_error_stub.dart' if (dart.library.io) 'io_error_io.dart';

/// Maps a raw SDK error to an [IdError]. The error's message is dropped.
///
/// GoTrue answers a wrong email code and an expired one alike
/// (`otp_expired`); [BackendIdRepository] tells them apart by the time since
/// it sent the code.
IdError idErrorOf(Object error) => switch (error) {
  // No status code: the request never got an answer. With one, it is an
  // HTTP 5xx from the server (e.g. GoTrue without its mail server).
  AuthRetryableFetchException(:final statusCode) =>
    statusCode == null ? IdError.network : IdError.unknown,
  // The web redirect return raises AuthException(statusCode: <error_code>,
  // code: <error>). GoTrue sends access_denied with an error_code
  // (signup_disabled, user_banned, …) for a server-side rejection, and
  // without one when the person cancels on Google's page.
  AuthException(code: 'access_denied', :final statusCode?)
      when !_httpStatus.hasMatch(statusCode) =>
    _authCodes[statusCode] ?? IdError.unknown,
  AuthException(:final code, :final statusCode) =>
    _authCodes[code] ??
        (statusCode == '429' ? IdError.rateLimited : IdError.unknown),
  http.ClientException() || TimeoutException() => IdError.network,
  GoogleSignInException(:final code) => switch (code) {
    GoogleSignInExceptionCode.canceled => IdError.cancelled,
    GoogleSignInExceptionCode.clientConfigurationError ||
    GoogleSignInExceptionCode.providerConfigurationError ||
    GoogleSignInExceptionCode.uiUnavailable => IdError.googleUnavailable,
    _ => IdError.unknown,
  },
  PlatformException(:final code) => switch (code) {
    'sign_in_canceled' => IdError.cancelled,
    'network_error' => IdError.network,
    _ => IdError.unknown,
  },
  _ when isIoError(error) => IdError.network,
  _ => IdError.unknown,
};

/// An HTTP status code, as opposed to a GoTrue `error_code` from the URL.
final _httpStatus = RegExp(r'^\d+$');

/// GoTrue error codes
/// (https://supabase.com/docs/guides/auth/debugging/error-codes).
const _authCodes = <String, IdError>{
  'otp_expired': IdError.codeExpired,
  'invalid_credentials': IdError.codeInvalid,
  'email_address_invalid': IdError.invalidEmail,
  'validation_failed': IdError.invalidEmail,
  'over_email_send_rate_limit': IdError.rateLimited,
  'over_request_rate_limit': IdError.rateLimited,
  'session_expired': IdError.sessionExpired,
  'session_not_found': IdError.sessionExpired,
  'refresh_token_not_found': IdError.sessionExpired,
  'refresh_token_already_used': IdError.sessionExpired,
  // A stored session that cannot be read back (reported on the auth stream).
  'session_missing': IdError.sessionExpired,
  // The web redirect returns `?error=access_denied` when the person cancels
  // on Google's page: no banner, as for any Google cancel.
  'access_denied': IdError.cancelled,
};
