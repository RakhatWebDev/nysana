import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/src/error_mapping.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthApiException,
        AuthException,
        AuthRetryableFetchException,
        AuthSessionMissingException,
        PostgrestException;

void main() {
  test('GoTrue error codes', () {
    const table = {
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
      'session_missing': IdError.sessionExpired,
      // The web redirect returns ?error=access_denied when the person
      // cancels on Google's page: no banner, as for any Google cancel.
      'access_denied': IdError.cancelled,
      'server_error': IdError.unknown,
      'signup_disabled': IdError.unknown,
    };
    for (final MapEntry(key: code, value: error) in table.entries) {
      expect(
        idErrorOf(AuthApiException('m', statusCode: '400', code: code)),
        error,
        reason: code,
      );
    }
  });

  test('access_denied with a GoTrue error_code is not a cancel', () {
    // The web redirect return: gotrue's getSessionFromUrl raises
    // AuthException(<error_description>, statusCode: <error_code>,
    // code: <error>). GoTrue adds an error_code to access_denied for a
    // server-side rejection, and none when the person cancels on Google.
    expect(
      idErrorOf(
        const AuthException(
          'x',
          statusCode: 'signup_disabled',
          code: 'access_denied',
        ),
      ),
      IdError.unknown,
    );
    expect(
      idErrorOf(
        const AuthException(
          'Error in URL with unspecified error_description',
          code: 'access_denied',
        ),
      ),
      IdError.cancelled,
    );
  });

  test('HTTP 429 without a known code is rate limiting', () {
    expect(
      idErrorOf(const AuthException('m', statusCode: '429')),
      IdError.rateLimited,
    );
  });

  test('network failures', () {
    expect(idErrorOf(AuthRetryableFetchException()), IdError.network);
    expect(idErrorOf(http.ClientException('m')), IdError.network);
    expect(idErrorOf(TimeoutException('m')), IdError.network);
  });

  test('IOException from a mid-body or TLS failure is network', () {
    for (final error in <Object>[
      const SocketException('m'),
      const HandshakeException('m'),
      const TlsException('m'),
      const HttpException('m'),
    ]) {
      expect(idErrorOf(error), IdError.network, reason: '$error');
    }
  });

  test('a server failure (HTTP 5xx) is not a missing connection', () {
    // GoTrue without its mail server: HTTP 500 unexpected_failure, which
    // gotrue raises as a retryable fetch error with the status code.
    expect(
      idErrorOf(AuthRetryableFetchException(message: 'm', statusCode: '500')),
      IdError.unknown,
    );
    expect(
      idErrorOf(AuthRetryableFetchException(message: 'm', statusCode: '503')),
      IdError.unknown,
    );
  });

  test('other auth and data failures are unknown', () {
    expect(idErrorOf(AuthSessionMissingException()), IdError.unknown);
    expect(idErrorOf(const AuthException('m')), IdError.unknown);
    expect(
      idErrorOf(const PostgrestException(message: 'm', code: '42501')),
      IdError.unknown,
    );
    expect(idErrorOf(StateError('m')), IdError.unknown);
  });

  test('google_sign_in exceptions', () {
    const table = {
      GoogleSignInExceptionCode.canceled: IdError.cancelled,
      GoogleSignInExceptionCode.clientConfigurationError:
          IdError.googleUnavailable,
      GoogleSignInExceptionCode.providerConfigurationError:
          IdError.googleUnavailable,
      GoogleSignInExceptionCode.uiUnavailable: IdError.googleUnavailable,
      GoogleSignInExceptionCode.interrupted: IdError.unknown,
      GoogleSignInExceptionCode.userMismatch: IdError.unknown,
      GoogleSignInExceptionCode.unknownError: IdError.unknown,
    };
    for (final MapEntry(key: code, value: error) in table.entries) {
      expect(
        idErrorOf(GoogleSignInException(code: code)),
        error,
        reason: '$code',
      );
    }
  });

  test('platform exceptions from the plugin channel', () {
    expect(
      idErrorOf(PlatformException(code: 'sign_in_canceled')),
      IdError.cancelled,
    );
    expect(
      idErrorOf(PlatformException(code: 'network_error')),
      IdError.network,
    );
    expect(
      idErrorOf(PlatformException(code: 'sign_in_failed')),
      IdError.unknown,
    );
  });
}
