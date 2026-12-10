// SupabaseProfileRepository against a MockClient: the requests it sends and
// how it reads the answers.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

String _jwt(String uid) {
  String part(Object json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  return '${part({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${part({'sub': uid, 'role': 'authenticated', 'exp': 4102444800})}.'
      'c2lnbmF0dXJl';
}

String _session(String uid) => jsonEncode({
  'access_token': _jwt(uid),
  'token_type': 'bearer',
  'expires_in': 3600,
  'expires_at': 4102444800,
  'refresh_token': 'refresh-$uid',
  'user': {
    'id': uid,
    'aud': 'authenticated',
    'email': '$uid@id.test',
    'created_at': '2026-11-18T00:00:00Z',
    'app_metadata': <String, Object?>{},
    'user_metadata': <String, Object?>{},
  },
});

http.Response _json(http.Request request, Object? body, {int status = 200}) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

String _describe(http.Request r) =>
    '${r.method} ${r.url.path}'
    '${r.body.isEmpty ? '' : ' ${jsonEncode(jsonDecode(r.body))}'}';

Matcher _okWith(Object? value) =>
    isA<RegistryOk<Object?>>().having((r) => r.value, 'value', value);

void main() {
  late List<http.Request> sent;
  late http.Response Function(http.Request request) answer;
  late SupabaseClient client;
  late List<Object> reported;
  late SupabaseProfileRepository repo;

  setUp(() {
    sent = [];
    answer = (r) => _json(r, null);
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'anon-key',
      httpClient: MockClient((request) async {
        sent.add(request);
        return answer(request);
      }),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    reported = [];
    repo = SupabaseProfileRepository(
      client,
      onError: (e, _) => reported.add(e),
    );
  });

  tearDown(() => client.dispose());

  Future<void> signIn([String uid = 'u1']) =>
      client.auth.recoverSession(_session(uid));

  group('publicPerson', () {
    test('a guest reads person_public by number', () async {
      answer = (r) => _json(r, {
        'nysana_no': 10001,
        'nysana_no_text': 'KZ-10001',
        'display_name_kk': 'Тестов Айдар',
        'display_name_ru': 'Тестов Айдар',
        'display_name_en': 'Testov Aidar',
        'country': 'KZ',
        'is_minor': false,
      });
      final result = await repo.publicPerson(10001);
      expect(
        result,
        _okWith(
          const PublicPerson(
            nysanaNo: 10001,
            nysanaNoText: 'KZ-10001',
            displayNameKk: 'Тестов Айдар',
            displayNameRu: 'Тестов Айдар',
            displayNameEn: 'Testov Aidar',
            country: 'KZ',
            isMinor: false,
          ),
        ),
      );
      expect(sent.single.url.path, '/rest/v1/person_public');
      expect(sent.single.url.queryParameters['nysana_no'], 'eq.10001');
      expect(
        sent.single.url.queryParameters['select'],
        isNot(contains('birth')),
      );
    });

    test('no row is no page', () async {
      answer = (r) => _json(r, <Object>[]);
      expect(await repo.publicPerson(10002), _okWith(null));
    });

    test('a failure is mapped, never thrown', () async {
      answer = (r) => throw http.ClientException('offline');
      final result = await repo.publicPerson(10001);
      expect(
        result,
        const RegistryFailed<PublicPerson?>(RegistryError.network),
      );
      expect(reported, hasLength(1));
    });
  });

  group('signed-in commands', () {
    test('without a user nothing is sent', () async {
      expect(
        await repo.setPublic('p1', true),
        const RegistryFailed<void>(RegistryError.notAuthorized),
      );
      expect(
        await repo.updatePerson('p1', country: 'KZ'),
        const RegistryFailed<void>(RegistryError.notAuthorized),
      );
      expect(sent, isEmpty);
    });

    test('setPublic calls set_publication_consent', () async {
      await signIn();
      expect(await repo.setPublic('p1', false), isA<RegistryOk<void>>());
      expect(sent.map(_describe), [
        'POST /rest/v1/rpc/set_publication_consent '
            '{"p_person":"p1","p_granted":false}',
      ]);
    });

    test('claimPreview and claimWithCode send the normalized code', () async {
      await signIn();
      answer = (r) => r.url.path.endsWith('claim_code_preview')
          ? _json(r, {
              'person_id': 'p9',
              'nysana_no': 10009,
              'nysana_no_text': 'KZ-10009',
              'display_name': 'Тестова Дана',
              'is_minor': true,
              'status': 'available',
            })
          : _json(r, {
              'person_id': 'p9',
              'nysana_no_text': 'KZ-10009',
              'role': 'manager',
            });
      final preview = await repo.claimPreview('abcde-fghjk', locale: 'ru');
      expect(
        preview,
        const RegistryOk(
          ClaimPreview(
            personId: 'p9',
            nysanaNoText: 'KZ-10009',
            displayName: 'Тестова Дана',
            isMinor: true,
            status: ClaimCodeStatus.available,
          ),
        ),
      );
      expect(
        await repo.claimWithCode('ABCDE FGHJK', ClaimAs.parent),
        const RegistryOk('p9'),
      );
      expect(sent.map(_describe), [
        'POST /rest/v1/rpc/claim_code_preview '
            '{"p_code":"ABCDEFGHJK","p_locale":"ru"}',
        'POST /rest/v1/rpc/claim_profile_with_code '
            '{"p_code":"ABCDEFGHJK","p_as":"parent"}',
      ]);
    });

    test(
      'updatePerson sends only the fields given and the forms named',
      () async {
        await signIn();
        final result = await repo.updatePerson(
          'p1',
          names: const NamesPatch({
            NameLocale.ru: NameForm(familyName: ' Тестов ', givenName: 'Айдар'),
            NameLocale.kk: null,
          }),
          birthDate: DateTime(1990, 5, 1),
        );
        expect(result, isA<RegistryOk<void>>());
        expect(sent.map(_describe), [
          'POST /rest/v1/rpc/update_person '
              '{"p_person":"p1","p_names":{"ru":{"family_name":"Тестов",'
              '"given_name":"Айдар"},"kk":null},"p_birth_date":"1990-05-01"}',
        ]);
      },
    );

    test('a raised key maps to its error', () async {
      await signIn();
      answer = (r) => _json(r, {
        'code': 'P0001',
        'message': 'minor_birth_date_locked',
      }, status: 400);
      expect(
        await repo.updatePerson('p1', birthDate: DateTime(2015)),
        const RegistryFailed<void>(RegistryError.minorBirthDateLocked),
      );
    });

    test('a used claim code maps to its error', () async {
      await signIn();
      answer = (r) => _json(r, {
        'code': 'P0001',
        'message': 'claim_code_used',
      }, status: 400);
      expect(
        await repo.claimWithCode('ABCDEFGHJK', ClaimAs.self),
        const RegistryFailed<String>(RegistryError.claimCodeUsed),
      );
    });

    test(
      'createManagedPerson sends every argument and reads the answer',
      () async {
        await signIn();
        answer = (r) => _json(r, {
          'status': 'created',
          'person_id': 'w1',
          'nysana_no': 10050,
          'nysana_no_text': 'KZ-10050',
        });
        final result = await repo.createManagedPerson(
          names: const PersonNamesInput(
            ru: NameForm(familyName: 'Тестов', givenName: 'Бала'),
          ),
          birthDate: DateTime(2016, 3, 2),
          sex: PersonSex.female,
          country: 'KZ',
          relation: WardRelation.parent,
          isMinor: true,
          guardianConsent: true,
          confirmNew: false,
        );
        expect(
          result,
          _okWith(
            const Registered(
              personId: 'w1',
              nysanaNo: 10050,
              nysanaNoText: 'KZ-10050',
            ),
          ),
        );
        expect(sent.map(_describe), [
          'POST /rest/v1/rpc/create_managed_person '
              '{"p_names":{"ru":{"family_name":"Тестов","given_name":"Бала"}},'
              '"p_birth_date":"2016-03-02","p_sex":"f","p_country":"KZ",'
              '"p_relation":"parent","p_is_minor":true,'
              '"p_guardian_consent":true,"p_confirm_new":false}',
        ]);
      },
    );

    test('person reads person_full and the name forms, with consent', () async {
      await signIn();
      answer = (r) => r.url.path == '/rest/v1/rpc/person_full'
          ? _json(r, {
              'id': 'p1',
              'nysana_no': 10001,
              'family_name': 'Тестов',
              'given_name': 'Айдар',
              'patronymic': null,
              'latin_name': 'Testov Aidar',
              'name_order': 'family_given',
              'sex': 'm',
              'country': 'KZ',
              'birth_date': '1990-05-01',
              'is_minor_profile': false,
              'consent_status': 'granted',
              'consent_scope': ['results_publication'],
            })
          : _json(r, [
              {
                'person_id': 'p1',
                'locale': 'kk',
                'family_name': 'Тестов',
                'given_name': 'Айдар',
                'patronymic': null,
              },
            ]);
      final result = await repo.person('p1');
      final profile = (result as RegistryOk<Profile>).value;
      expect(profile.nysanaNoText, 'KZ-10001');
      expect(profile.isPublic, isTrue);
      expect(profile.birthDate, DateTime.utc(1990, 5, 1));
      expect(profile.names.kk?.givenName, 'Айдар');
      expect(profile.names.ru, isNull);
    });
  });

  group('NamesPatch', () {
    test('trims, drops the latin patronymic, keeps removals', () {
      const patch = NamesPatch({
        NameLocale.latin: NameForm(
          familyName: 'Testov',
          givenName: ' Aidar ',
          patronymic: 'X',
        ),
        NameLocale.ru: null,
      });
      expect(patch.toJson(), {
        'latin': {'family_name': 'Testov', 'given_name': 'Aidar'},
        'ru': null,
      });
    });
  });

  group('PublicPerson.displayName', () {
    const p = PublicPerson(
      nysanaNo: 1,
      nysanaNoText: 'KZ-0001',
      displayNameKk: '',
      displayNameRu: 'Тестов Айдар',
      displayNameEn: 'Testov Aidar',
      isMinor: false,
    );
    test('the language, else any name', () {
      expect(p.displayName('en'), 'Testov Aidar');
      expect(p.displayName('kk'), 'Тестов Айдар');
    });
  });
}
