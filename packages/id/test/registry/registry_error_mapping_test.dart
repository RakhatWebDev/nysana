import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/src/registry/registry_error_mapping.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

void main() {
  test('the keys the migration raises', () {
    const table = {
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
    };
    for (final MapEntry(key: key, value: error) in table.entries) {
      expect(
        registryErrorOf(PostgrestException(message: key, code: 'P0001')),
        error,
        reason: key,
      );
    }
  });

  test('SQLSTATE 42501 with another message is notAuthorized', () {
    expect(
      registryErrorOf(
        const PostgrestException(
          message: 'permission denied for table app_user',
          code: '42501',
        ),
      ),
      RegistryError.notAuthorized,
    );
  });

  test('other PostgREST failures are unknown', () {
    for (final e in const [
      PostgrestException(message: 'nysana_no_immutable', code: 'P0001'),
      // Operator-only keys: their texts live in apps/admin.
      PostgrestException(message: 'request_not_pending', code: 'P0001'),
      PostgrestException(message: 'profile_conflict', code: 'P0001'),
      PostgrestException(message: 'unknown_request', code: '22023'),
      PostgrestException(message: 'action_invalid', code: '22023'),
      PostgrestException(message: 'merge_into_merged', code: 'P0001'),
      // A bad sex value: the column's check constraint, raw.
      PostgrestException(
        message: 'new row for relation "person" violates check constraint',
        code: '23514',
      ),
    ]) {
      expect(registryErrorOf(e), RegistryError.unknown, reason: e.message);
    }
  });

  test('a missing connection is network', () {
    for (final e in <Object>[
      http.ClientException('Connection refused'),
      TimeoutException('m'),
      const SocketException('Failed host lookup'),
      AuthRetryableFetchException(),
    ]) {
      expect(registryErrorOf(e), RegistryError.network, reason: '$e');
    }
  });

  test('anything else is unknown', () {
    expect(registryErrorOf(StateError('m')), RegistryError.unknown);
    expect(registryErrorOf(const FormatException('m')), RegistryError.unknown);
  });
}
