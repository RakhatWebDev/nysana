// Email sign-in on the local Supabase stack (task 3, R3.9): a real client,
// the code read from Mailpit, the Nysana ID reads under RLS. Synthetic
// people only; a fresh address per run, so it can be re-run.
@Tags(['it'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'support/local_supabase.dart';

Future<void> until(IdRepository repo, bool Function(Session) done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!done(repo.current)) {
    if (DateTime.now().isAfter(deadline)) {
      fail('still ${repo.current}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late LocalSupabase local;
  late SupabaseClient client;
  late BackendIdRepository repo;

  setUpAll(() async {
    // `flutter test` answers every HTTP request with 400 once a widget
    // binding is initialised; plain test() has none, and this pins that.
    expect(HttpOverrides.current, isNull);
    local = await LocalSupabase.open();
  });

  tearDownAll(() => local.close());

  setUp(() {
    client = local.client();
    repo = BackendIdRepository(
      SupabaseIdBackend(client, NoGoogle()),
      // Raw errors never reach the session; show them when a step fails.
      onError: (e, _) => printOnFailure('raw error: $e'),
    );
  });

  tearDown(() async {
    await repo.dispose();
    await client.dispose();
  });

  test('email code → no profile → wards, claim, register → loaded → '
      'sign-out', () async {
    // Restoring → guest: no stored session in a fresh client.
    await until(repo, (s) => s is GuestSession);

    final email = 'id-it-${DateTime.now().microsecondsSinceEpoch}@id.test';
    expect(await repo.sendEmailCode(email), const IdResult.ok());
    expect(repo.current, const GuestSession());
    final code = await local.emailCode(email);

    // GoTrue rejects a wrong code like an expired one; a code sent just now
    // is reported as wrong.
    final wrong = code == '000000' ? '111111' : '000000';
    expect(
      await repo.verifyEmailCode(email, wrong),
      const IdResult.failed(IdError.codeInvalid),
    );

    expect(await repo.verifyEmailCode(email, code), const IdResult.ok());
    final fresh = repo.current as SignedInSession;
    expect(fresh.email, email);
    expect(fresh.profile, const ProfileNone());
    expect(fresh.isOperator, isFalse);
    expect(fresh.wards, isEmpty);

    // A child and an adult managed by this user, and a claim on the adult:
    // the registry RPCs are called directly (tasks 5–7 wrap them).
    final child = await client.rpc<Map<String, dynamic>>(
      'create_managed_person',
      params: {
        'p_names': {
          'ru': {'family_name': 'Синтетова', 'given_name': 'Дочь'},
          'latin': {'family_name': 'Sintetova', 'given_name': 'Doch'},
        },
        'p_birth_date': '2015-05-05',
        'p_sex': 'f',
        'p_country': 'KZ',
        'p_relation': 'parent',
        'p_is_minor': true,
        'p_guardian_consent': true,
        'p_confirm_new': true,
      },
    );
    final adult = await client.rpc<Map<String, dynamic>>(
      'create_managed_person',
      params: {
        'p_names': {
          'kk': {'family_name': 'Синтетов', 'given_name': 'Ата'},
        },
        'p_birth_date': '1950-01-01',
        'p_sex': 'm',
        'p_country': 'KZ',
        'p_relation': 'creator',
        'p_confirm_new': true,
      },
    );
    final claimId = await client.rpc<String>(
      'request_profile',
      params: {'p_person': adult['person_id']},
    );

    expect(await repo.refresh(), const IdResult.ok());
    final withWards = repo.current as SignedInSession;
    final claim = (withWards.profile as ProfileNone).pendingClaim!;
    expect(claim.id, claimId);
    expect(claim.personId, adult['person_id']);
    expect(withWards.wards.map((w) => w.personId), [
      child['person_id'],
      adult['person_id'],
    ]);
    final (childWard, adultWard) = (withWards.wards[0], withWards.wards[1]);
    expect(childWard.isMinor, isTrue);
    expect(childWard.relation, WardRelation.parent);
    expect(childWard.nysanaNoText, child['nysana_no_text']);
    expect(childWard.names.displayName('ru'), 'Синтетова Дочь');
    expect(childWard.names.displayName('en'), 'Sintetova Doch');
    expect(adultWard.isMinor, isFalse);
    expect(adultWard.relation, WardRelation.creator);
    expect(
      adultWard.names.kk,
      const NameForm(familyName: 'Синтетов', givenName: 'Ата'),
    );

    // Own registration, then refresh() → loaded with a KZ- number.
    final created = await client.rpc<Map<String, dynamic>>(
      'register_self',
      params: {
        'p_names': {
          'ru': {
            'family_name': 'Синтетова',
            'given_name': 'Мама',
            'patronymic': 'Тестовна',
          },
          'latin': {'family_name': 'Sintetova', 'given_name': 'Mama'},
        },
        'p_birth_date': '1990-04-12',
        'p_sex': 'f',
        'p_country': 'KZ',
        'p_confirm_new': true,
      },
    );
    expect(created['status'], 'created');

    expect(await repo.refresh(), const IdResult.ok());
    final loaded = repo.current as SignedInSession;
    final profile = (loaded.profile as ProfileLoaded).profile;
    expect(profile.personId, created['person_id']);
    expect(profile.nysanaNo, created['nysana_no']);
    expect(profile.nysanaNoText, created['nysana_no_text']);
    expect(profile.nysanaNoText, matches(RegExp(r'^KZ-\d{4,}$')));
    expect(
      profile.names.ru,
      const NameForm(
        familyName: 'Синтетова',
        givenName: 'Мама',
        patronymic: 'Тестовна',
      ),
    );
    expect(profile.names.latin, 'Sintetova Mama');
    expect(profile.birthDate, DateTime.utc(1990, 4, 12));
    expect(profile.sex, PersonSex.female);
    expect(profile.country, 'KZ');
    expect(loaded.wards, hasLength(2));

    // The operator flag (the owner seeds it outside the repository).
    await local.makeOperator(IdUser(id: loaded.userId));
    await repo.refresh();
    expect((repo.current as SignedInSession).isOperator, isTrue);

    expect(await repo.signOut(), const IdResult.ok());
    expect(repo.current, const GuestSession());
    expect(client.auth.currentSession, isNull);
  });
}
