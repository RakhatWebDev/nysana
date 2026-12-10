// SupabaseRegistryRepository against a MockClient: the requests it sends
// (paths, JSON bodies, order) and how it reads the answers. The registry
// RPCs against a real server are test/it/registry_test.dart.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, PostgrestException, SupabaseClient;

/// An access token whose `exp` is 2100-01-01: never refreshed in a test.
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

http.Response _empty(http.Request request, int status) =>
    http.Response('', status, request: request);

/// `METHOD /path?query {json body}`.
String _describe(http.Request r) =>
    '${r.method} ${r.url.path}${r.url.hasQuery ? '?${r.url.query}' : ''}'
    '${r.body.isEmpty ? '' : ' ${jsonEncode(jsonDecode(r.body))}'}';

const _search = PersonNamesInput(
  latin: NameForm(familyName: 'Testov', givenName: 'Aidar'),
);
const _searchJson = '{"latin":{"family_name":"Testov","given_name":"Aidar"}}';

const _rows = [
  {
    'person_id': 'p1',
    'nysana_no_text': 'KZ-10001',
    'display_name': 'Тестов Айдар',
    'birth_year': 1990,
    'country': 'KZ',
    'has_owner': false,
  },
  {
    'person_id': 'p2',
    'nysana_no_text': 'KZ-10007',
    'display_name': null,
    'birth_year': null,
    'country': null,
    'has_owner': true,
  },
];

const _candidates = [
  PersonCandidate(
    personId: 'p1',
    nysanaNoText: 'KZ-10001',
    displayName: 'Тестов Айдар',
    birthYear: 1990,
    country: 'KZ',
    hasOwner: false,
  ),
  PersonCandidate(
    personId: 'p2',
    nysanaNoText: 'KZ-10007',
    displayName: '',
    hasOwner: true,
  ),
];

/// RegistryOk compares its value with ==: a list result is matched by value.
Matcher _okWith(Object? value) =>
    isA<RegistryOk<Object?>>().having((r) => r.value, 'value', value);

String _localeUpsert(String uid, String code) =>
    'POST /rest/v1/app_user?on_conflict=id {"id":"$uid","locale":"$code"}';
String _localeUpdate(String uid, String code) =>
    'PATCH /rest/v1/app_user?id=eq.$uid {"locale":"$code"}';
String _find(int? year) =>
    'POST /rest/v1/rpc/find_person_candidates '
    '{"p_names":$_searchJson,"p_birth_year":$year}';

void main() {
  late List<http.Request> sent;
  late http.Response Function(http.Request request) answer;
  late SupabaseClient client;
  late List<Object> reported;
  late SupabaseRegistryRepository repo;

  /// The server: the locale writes succeed, the RPCs answer [rpc].
  http.Response Function(http.Request) server(
    http.Response Function(http.Request request) rpc,
  ) =>
      (request) => request.url.path == '/rest/v1/app_user'
      ? _empty(request, request.method == 'POST' ? 201 : 204)
      : rpc(request);

  setUp(() {
    sent = [];
    answer = server((r) => _json(r, _rows));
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
    repo = SupabaseRegistryRepository(
      client,
      onError: (e, _) => reported.add(e),
    );
  });

  tearDown(() => client.dispose());

  Future<void> signIn([String uid = 'u1']) =>
      client.auth.recoverSession(_session(uid));

  group('findCandidates', () {
    test(
      'writes the locale, then searches; rows kept in server order',
      () async {
        await signIn();
        final result = await repo.findCandidates(
          _search,
          birthYear: 1990,
          languageCode: 'ru',
        );
        expect(result, _okWith(_candidates));
        expect(sent.map(_describe), [
          _localeUpsert('u1', 'ru'),
          _localeUpdate('u1', 'ru'),
          _find(1990),
        ]);
        expect(
          sent.first.headers['Prefer'],
          contains('resolution=ignore-duplicates'),
        );
        expect(reported, isEmpty);
      },
    );

    test('no locale call when the code is unchanged', () async {
      await signIn();
      await repo.findCandidates(_search, languageCode: 'ru');
      sent.clear();
      await repo.findCandidates(_search, languageCode: 'ru');
      expect(sent.map(_describe), [_find(null)]);
    });

    test('a new locale call after a language change', () async {
      await signIn();
      await repo.findCandidates(_search, languageCode: 'ru');
      sent.clear();
      await repo.findCandidates(_search, languageCode: 'kk');
      expect(sent.map(_describe), [
        _localeUpsert('u1', 'kk'),
        _localeUpdate('u1', 'kk'),
        _find(null),
      ]);
    });

    test('another user is written for anew', () async {
      await signIn();
      await repo.findCandidates(_search, languageCode: 'ru');
      await signIn('u2');
      sent.clear();
      await repo.findCandidates(_search, languageCode: 'ru');
      expect(sent.map(_describe), [
        _localeUpsert('u2', 'ru'),
        _localeUpdate('u2', 'ru'),
        _find(null),
      ]);
    });

    test('a failed locale write is the failure, clears the cache and sends '
        'no RPC', () async {
      await signIn();
      expect(await repo.setLocale('ru'), const RegistryOk<void>(null));
      answer = (request) => request.method == 'PATCH'
          ? throw http.ClientException('Connection reset')
          : server((r) => _json(r, _rows))(request);
      sent.clear();
      expect(
        await repo.findCandidates(_search, languageCode: 'kk'),
        const RegistryFailed<List<PersonCandidate>>(RegistryError.network),
      );
      expect(sent.map(_describe), [
        _localeUpsert('u1', 'kk'),
        _localeUpdate('u1', 'kk'),
      ]);
      expect(reported.single, isA<http.ClientException>());

      // 'ru' was written before, but the cache is gone: written again.
      answer = server((r) => _json(r, _rows));
      sent.clear();
      expect(
        await repo.findCandidates(_search, languageCode: 'ru'),
        _okWith(_candidates),
      );
      expect(sent.map(_describe), [
        _localeUpsert('u1', 'ru'),
        _localeUpdate('u1', 'ru'),
        _find(null),
      ]);
    });
  });

  group('setLocale', () {
    test(
      'always writes, upsert then update; a later search skips it',
      () async {
        await signIn();
        expect(await repo.setLocale('ru'), const RegistryOk<void>(null));
        expect(await repo.setLocale('ru'), const RegistryOk<void>(null));
        await repo.findCandidates(_search, languageCode: 'ru');
        expect(sent.map(_describe), [
          _localeUpsert('u1', 'ru'),
          _localeUpdate('u1', 'ru'),
          _localeUpsert('u1', 'ru'),
          _localeUpdate('u1', 'ru'),
          _find(null),
        ]);
      },
    );
  });

  group('registerSelf', () {
    Future<RegistryResult<RegisterOutcome>> register({
      DateTime? birthDate,
      PersonSex sex = PersonSex.male,
      bool confirmNew = false,
      String languageCode = 'ru',
    }) => repo.registerSelf(
      names: _search,
      birthDate: birthDate ?? DateTime(1990, 5, 1),
      sex: sex,
      country: 'KZ',
      confirmNew: confirmNew,
      languageCode: languageCode,
    );

    test(
      'sends all five keys after the locale; created → Registered',
      () async {
        await signIn();
        answer = server(
          (r) => _json(r, {
            'status': 'created',
            'person_id': 'p9',
            'nysana_no': 10009,
            'nysana_no_text': 'KZ-10009',
          }),
        );
        expect(
          await register(),
          const RegistryOk<RegisterOutcome>(
            Registered(
              personId: 'p9',
              nysanaNo: 10009,
              nysanaNoText: 'KZ-10009',
            ),
          ),
        );
        expect(sent.map(_describe), [
          _localeUpsert('u1', 'ru'),
          _localeUpdate('u1', 'ru'),
          'POST /rest/v1/rpc/register_self {"p_names":$_searchJson,'
              '"p_birth_date":"1990-05-01","p_sex":"m","p_country":"KZ",'
              '"p_confirm_new":false}',
        ]);
      },
    );

    test('female and confirmNew are sent as f and true', () async {
      await signIn();
      await register(sex: PersonSex.female, confirmNew: true);
      final body = jsonDecode(sent.last.body) as Map<String, dynamic>;
      expect(body['p_sex'], 'f');
      expect(body['p_confirm_new'], isTrue);
    });

    test("p_birth_date is the date's own day, never shifted to UTC", () async {
      debugPrint('timeZoneOffset: ${DateTime.now().timeZoneOffset}');
      await signIn();
      await register(birthDate: DateTime(1992, 6, 15));
      await register(birthDate: DateTime.utc(1992, 6, 15));
      final dates = [
        for (final r in sent)
          if (r.url.path.endsWith('/register_self'))
            (jsonDecode(r.body) as Map<String, dynamic>)['p_birth_date'],
      ];
      expect(dates, ['1992-06-15', '1992-06-15']);
    });

    test('similar records → CandidatesFound, same rows', () async {
      await signIn();
      answer = server(
        (r) => _json(r, {'status': 'candidates', 'candidates': _rows}),
      );
      expect(
        await register(),
        const RegistryOk<RegisterOutcome>(CandidatesFound(_candidates)),
      );
    });

    test('a server rejection maps to its RegistryError; raw text only to '
        'onError', () async {
      await signIn();
      answer = server(
        (r) => _json(r, {
          'code': 'P0001',
          'details': null,
          'hint': null,
          'message': 'already_registered',
        }, status: 400),
      );
      final result = await register();
      expect(
        result,
        const RegistryFailed<RegisterOutcome>(RegistryError.alreadyRegistered),
      );
      expect(reported.single, isA<PostgrestException>());
      expect('$result', isNot(contains('already_registered')));
    });

    test('"JWT issued at future" is retried once', () async {
      await signIn();
      var calls = 0;
      answer = server((r) {
        calls++;
        return calls == 1
            ? _json(r, {
                'code': 'PGRST303',
                'details': 'Unauthorized',
                'hint': null,
                'message': 'JWT issued at future',
              }, status: 401)
            : _json(r, {
                'status': 'created',
                'person_id': 'p9',
                'nysana_no': 10009,
                'nysana_no_text': 'KZ-10009',
              });
      });
      expect(await register(), isA<RegistryOk<RegisterOutcome>>());
      expect(calls, 2);
    });
  });

  group('requestProfile', () {
    test(
      'trims the note, sends null for a blank one, writes no locale',
      () async {
        await signIn();
        answer = server((r) => _json(r, 'r-1'));
        expect(
          await repo.requestProfile('p1', note: '  it  '),
          const RegistryOk('r-1'),
        );
        expect(
          await repo.requestProfile('p1', note: '   '),
          const RegistryOk('r-1'),
        );
        expect(await repo.requestProfile('p1'), const RegistryOk('r-1'));
        expect(sent.map(_describe), [
          'POST /rest/v1/rpc/request_profile {"p_person":"p1","p_note":"it"}',
          'POST /rest/v1/rpc/request_profile {"p_person":"p1","p_note":null}',
          'POST /rest/v1/rpc/request_profile {"p_person":"p1","p_note":null}',
        ]);
      },
    );
  });

  test('signed out: notAuthorized, and nothing is sent', () async {
    expect(
      await repo.findCandidates(_search, languageCode: 'ru'),
      const RegistryFailed<List<PersonCandidate>>(RegistryError.notAuthorized),
    );
    expect(
      await repo.registerSelf(
        names: _search,
        birthDate: DateTime(1990),
        sex: PersonSex.male,
        country: 'KZ',
        confirmNew: false,
        languageCode: 'ru',
      ),
      const RegistryFailed<RegisterOutcome>(RegistryError.notAuthorized),
    );
    expect(
      await repo.requestProfile('p1'),
      const RegistryFailed<String>(RegistryError.notAuthorized),
    );
    expect(
      await repo.setLocale('ru'),
      const RegistryFailed<void>(RegistryError.notAuthorized),
    );
    expect(sent, isEmpty);
    expect(reported, isEmpty);
  });

  test(
    'an unexpected response shape is unknown, reported to onError',
    () async {
      await signIn();
      answer = server((r) => _json(r, {'unexpected': true}));
      expect(
        await repo.findCandidates(_search, languageCode: 'ru'),
        const RegistryFailed<List<PersonCandidate>>(RegistryError.unknown),
      );
      answer = server((r) => _json(r, {'status': 'something_new'}));
      expect(
        await repo.registerSelf(
          names: _search,
          birthDate: DateTime(1990),
          sex: PersonSex.male,
          country: 'KZ',
          confirmNew: false,
          languageCode: 'ru',
        ),
        const RegistryFailed<RegisterOutcome>(RegistryError.unknown),
      );
      answer = server(
        (r) => _json(r, [
          {'person_id': 'p1'},
        ]),
      );
      expect(
        await repo.findCandidates(_search, languageCode: 'ru'),
        const RegistryFailed<List<PersonCandidate>>(RegistryError.unknown),
      );
      answer = server((r) => _json(r, 42));
      expect(
        await repo.requestProfile('p1'),
        const RegistryFailed<String>(RegistryError.unknown),
      );
      expect(reported, hasLength(4));
    },
  );

  test('a missing connection is network', () async {
    await signIn();
    await repo.setLocale('ru');
    answer = (_) => throw http.ClientException('Failed host lookup');
    expect(
      await repo.findCandidates(_search, languageCode: 'ru'),
      const RegistryFailed<List<PersonCandidate>>(RegistryError.network),
    );
  });
}
