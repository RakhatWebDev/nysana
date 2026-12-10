// The registry calls on the local Supabase stack (task 5a, R5a.15): real
// users signed in by email code, SupabaseRegistryRepository over the
// Nysana ID RPCs under RLS. Synthetic people only: fresh addresses, and a
// per-run suffix on every family name, so a rerun never matches an earlier
// run's records.
@Tags(['it'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'support/local_supabase.dart';

/// This run's clock in base 26 over a–z.
final _suffix = _letters(DateTime.now().microsecondsSinceEpoch);

String _letters(int n) {
  final out = StringBuffer();
  for (var rest = n; rest > 0; rest ~/= 26) {
    out.write(String.fromCharCode(0x61 + rest % 26));
  }
  return out.toString().split('').reversed.join();
}

var _addresses = 0;

Future<void> until(IdRepository repo, bool Function(Session) done) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!done(repo.current)) {
    if (DateTime.now().isAfter(deadline)) {
      fail('still ${repo.current}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// One signed-in user: its own client, Nysana ID and registry over it.
final class _User {
  _User(this.client, this.id, this.registry);

  final SupabaseClient client;
  final BackendIdRepository id;
  final SupabaseRegistryRepository registry;

  ProfileState get profile => (id.current as SignedInSession).profile;
}

void main() {
  late LocalSupabase local;

  setUpAll(() async {
    // `flutter test` answers every HTTP request with 400 once a widget
    // binding is initialised; plain test() has none, and this pins that.
    expect(HttpOverrides.current, isNull);
    local = await LocalSupabase.open();
  });

  tearDownAll(() => local.close());

  /// A fresh address signed in by email code, without a profile yet.
  Future<_User> signIn() async {
    final client = local.client();
    final id = BackendIdRepository(
      SupabaseIdBackend(client, NoGoogle()),
      // Raw errors never reach a result; show them when a step fails.
      onError: (e, _) => printOnFailure('raw id error: $e'),
    );
    final registry = SupabaseRegistryRepository(
      client,
      onError: (e, _) => printOnFailure('raw registry error: $e'),
    );
    addTearDown(() async {
      await id.dispose();
      await client.dispose();
    });
    await until(id, (s) => s is GuestSession);
    final email = 't5-it-$_suffix-${++_addresses}@id.test';
    expect(await id.sendEmailCode(email), const IdResult.ok());
    final code = await local.emailCode(email);
    expect(await id.verifyEmailCode(email, code), const IdResult.ok());
    await until(id, (s) => s is SignedInSession && s.profile is ProfileNone);
    return _User(client, id, registry);
  }

  test('A: a fresh address registers itself and gets a KZ number', () async {
    final user = await signIn();
    final names = PersonNamesInput(
      latin: NameForm(familyName: 'Ita$_suffix', givenName: 'Aidar'),
    );
    Future<RegistryResult<RegisterOutcome>> register() =>
        user.registry.registerSelf(
          names: names,
          birthDate: DateTime(1990, 5, 1),
          sex: PersonSex.male,
          country: 'KZ',
          confirmNew: false,
          languageCode: 'ru',
        );

    expect(await user.registry.setLocale('ru'), const RegistryOk<void>(null));
    final found = await user.registry.findCandidates(
      names,
      birthYear: 1990,
      languageCode: 'ru',
    );
    expect(found, isA<RegistryOk<List<PersonCandidate>>>());
    expect((found as RegistryOk<List<PersonCandidate>>).value, isEmpty);

    final registered = await register();
    expect(registered, isA<RegistryOk<RegisterOutcome>>());
    final outcome = (registered as RegistryOk<RegisterOutcome>).value;
    expect(outcome, isA<Registered>());
    final created = outcome as Registered;

    expect(await user.id.refresh(), const IdResult.ok());
    final profile = (user.profile as ProfileLoaded).profile;
    expect(profile.personId, created.personId);
    expect(profile.nysanaNo, created.nysanaNo);
    expect(profile.nysanaNoText, created.nysanaNoText);
    expect(profile.nysanaNoText, matches(RegExp(r'^KZ-\d{4,}$')));

    expect(
      await register(),
      const RegistryFailed<RegisterOutcome>(RegistryError.alreadyRegistered),
    );
  });

  test('B: an ownerless managed record is found, claimed once, and offered '
      'as similar', () async {
    final family = 'Тестова$_suffix';
    final creator = await signIn();
    final managed = await creator.client.rpc<Map<String, dynamic>>(
      'create_managed_person',
      params: {
        'p_names': {
          'kk': {'family_name': family, 'given_name': 'Әйгерім'},
          'ru': {'family_name': family, 'given_name': 'Айгерим'},
        },
        'p_birth_date': '1988-02-03',
        'p_sex': 'f',
        'p_country': 'KZ',
        'p_relation': 'creator',
        'p_confirm_new': true,
      },
    );
    expect(managed['status'], 'created');
    final personId = managed['person_id'] as String;

    final user = await signIn();
    final names = PersonNamesInput(
      ru: NameForm(familyName: family, givenName: 'Айгерим'),
    );
    Future<PersonCandidate> findIn(String languageCode) async {
      final found = await user.registry.findCandidates(
        names,
        birthYear: 1988,
        languageCode: languageCode,
      );
      expect(found, isA<RegistryOk<List<PersonCandidate>>>());
      final candidates = (found as RegistryOk<List<PersonCandidate>>).value;
      return candidates.singleWhere((c) => c.personId == personId);
    }

    expect(await user.registry.setLocale('ru'), const RegistryOk<void>(null));
    final inRu = await findIn('ru');
    expect(inRu.hasOwner, isFalse);
    expect(inRu.displayName, '$family Айгерим');

    expect(await user.registry.setLocale('kk'), const RegistryOk<void>(null));
    expect((await findIn('kk')).displayName, '$family Әйгерім');

    final requested = await user.registry.requestProfile(personId, note: 'it');
    expect(requested, isA<RegistryOk<String>>());
    expect(await user.id.refresh(), const IdResult.ok());
    final claim = (user.profile as ProfileNone).pendingClaim!;
    expect(claim.personId, personId);
    expect(claim.id, (requested as RegistryOk<String>).value);

    expect(
      await user.registry.requestProfile(personId, note: 'it'),
      const RegistryFailed<String>(RegistryError.requestPending),
    );

    final registered = await user.registry.registerSelf(
      names: names,
      birthDate: DateTime(1988, 2, 3),
      sex: PersonSex.female,
      country: 'KZ',
      confirmNew: false,
      languageCode: 'ru',
    );
    expect(registered, isA<RegistryOk<RegisterOutcome>>());
    final outcome = (registered as RegistryOk<RegisterOutcome>).value;
    expect(outcome, isA<CandidatesFound>());
    final similar = (outcome as CandidatesFound).candidates.singleWhere(
      (c) => c.personId == personId,
    );
    expect(similar.birthYear, 1988);
    expect(similar.country, 'KZ');
    expect(similar.hasOwner, isFalse);

    // The same call raw: the candidate rows carry exactly these fields.
    final raw = await user.client.rpc<Map<String, dynamic>>(
      'register_self',
      params: {
        'p_names': names.toJson(),
        'p_birth_date': '1988-02-03',
        'p_sex': 'f',
        'p_country': 'KZ',
        'p_confirm_new': false,
      },
    );
    expect(raw['status'], 'candidates');
    for (final row in raw['candidates'] as List<dynamic>) {
      expect((row as Map<String, dynamic>).keys.toSet(), {
        'person_id',
        'nysana_no_text',
        'display_name',
        'birth_year',
        'country',
        'has_owner',
      });
    }
  });

  test(
    'C: the server rejects a half-filled form and an under-18 date',
    () async {
      // A fresh user without a person: a registered one would get
      // already_registered first. register_self checks, in order (migration
      // 20261117000100, register_self): names → birth_date_required →
      // already_registered → minor_requires_guardian → candidates.
      final user = await signIn();
      Future<RegistryResult<RegisterOutcome>> register(
        String givenName,
        DateTime birthDate,
      ) => user.registry.registerSelf(
        names: PersonNamesInput(
          latin: NameForm(familyName: 'Itc$_suffix', givenName: givenName),
        ),
        birthDate: birthDate,
        sex: PersonSex.male,
        country: 'KZ',
        confirmNew: false,
        languageCode: 'ru',
      );

      expect(
        await register('  ', DateTime(1990, 1, 1)),
        const RegistryFailed<RegisterOutcome>(RegistryError.namesRequired),
      );
      final now = DateTime.now();
      expect(
        await register('Aidar', DateTime(now.year - 10, 1, 1)),
        const RegistryFailed<RegisterOutcome>(
          RegistryError.minorRequiresGuardian,
        ),
      );

      expect(await user.id.refresh(), const IdResult.ok());
      expect(user.profile, const ProfileNone());
    },
  );
}
