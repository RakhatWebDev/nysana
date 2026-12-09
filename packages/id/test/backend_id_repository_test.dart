// Every state transition of BackendIdRepository (task 3, R3.6), driven
// through the real state machine with a scripted IdBackend.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthApiException, AuthRetryableFetchException, PostgrestException;

import 'support/fake_backend.dart';

/// GoTrue answers a wrong code and an expired one alike.
const _otpRejected = AuthApiException(
  'Token has expired or is invalid',
  statusCode: '403',
  code: 'otp_expired',
);

Future<void> settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

SignedInSession signedIn(
  ProfileState profile, {
  IdUser user = alice,
  bool isOperator = false,
  List<Ward> wards = const [],
}) => SignedInSession(
  userId: user.id,
  email: user.email,
  profile: profile,
  isOperator: isOperator,
  wards: wards,
);

Profile profileOf(PersonRecord r) => Profile(
  personId: r.personId,
  nysanaNo: r.nysanaNo,
  names: r.names,
  sex: r.sex,
  country: r.country,
  birthDate: r.birthDate,
  isMinorProfile: r.isMinorProfile,
  isPublic: r.isPublic,
);

void main() {
  late FakeIdBackend backend;
  late DateTime now;
  late BackendIdRepository repo;

  setUp(() {
    backend = FakeIdBackend();
    now = DateTime.utc(2026, 11, 17, 12);
    repo = BackendIdRepository(backend, clock: () => now);
  });

  tearDown(() async {
    await repo.dispose();
    await backend.dispose();
  });

  void giveProfile(IdUser user, PersonRecord r) {
    backend.personIdOf[user.id] = r.personId;
    backend.records[r.personId] = r;
  }

  Future<void> signInAsAlice() async {
    backend.restore(alice);
    await settle();
  }

  group('restoring', () {
    test('starts restoring', () {
      expect(repo.current, const SessionRestoring());
    });

    test('restoring → guest', () async {
      backend.restore();
      await settle();
      expect(repo.current, const GuestSession());
    });

    test('restoring → signed in, profile none', () async {
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileNone()));
    });

    test('restoring → signed in, profile loading → loaded', () async {
      final me = record('p-alice', 10001);
      giveProfile(alice, me);
      backend.gate = Completer<void>();
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileLoading()));

      backend.gate!.complete();
      await settle();
      expect(repo.current, signedIn(ProfileLoaded(profileOf(me))));
    });

    test('restoring → signed in, profile failed (never none)', () async {
      backend.readError = http.ClientException('offline');
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileFailed(IdError.network)));
    });
  });

  group('email code', () {
    setUp(() async {
      backend.restore();
      await settle();
    });

    test('code sent: the session does not change', () async {
      final result = await repo.sendEmailCode('alice@id.test');
      expect(result, const IdResult.ok());
      expect(backend.calls, ['sendEmailCode(alice@id.test)']);
      expect(repo.current, const GuestSession());
    });

    test(
      'code sent, then verified → signed in with the profile read',
      () async {
        giveProfile(alice, record('p-alice', 10001));
        await repo.sendEmailCode('alice@id.test');
        final result = await repo.verifyEmailCode('alice@id.test', '123456');
        expect(result, const IdResult.ok());
        expect(
          backend.calls,
          contains('verifyEmailCode(alice@id.test, 123456)'),
        );
        expect(
          repo.current,
          signedIn(ProfileLoaded(profileOf(record('p-alice', 10001)))),
        );
      },
    );

    test('surrounding spaces are trimmed', () async {
      await repo.sendEmailCode('  alice@id.test ');
      await repo.verifyEmailCode(' alice@id.test', ' 123456 ');
      expect(backend.calls.take(2), [
        'sendEmailCode(alice@id.test)',
        'verifyEmailCode(alice@id.test, 123456)',
      ]);
    });

    test('a malformed email is rejected without a network call', () async {
      for (final email in ['', 'alice', 'alice@', '@id.test', 'a b@id.test']) {
        expect(
          await repo.sendEmailCode(email),
          const IdResult.failed(IdError.invalidEmail),
          reason: email,
        );
        expect(
          await repo.verifyEmailCode(email, '123456'),
          const IdResult.failed(IdError.invalidEmail),
          reason: email,
        );
      }
      expect(backend.calls, isEmpty);
    });

    test('a code that is not six digits is rejected locally', () async {
      for (final code in ['', '12345', '1234567', '12a456', '123 456']) {
        expect(
          await repo.verifyEmailCode('alice@id.test', code),
          const IdResult.failed(IdError.codeInvalid),
          reason: code,
        );
      }
      expect(backend.calls, isEmpty);
    });

    test('wrong code → codeInvalid', () async {
      await repo.sendEmailCode('alice@id.test');
      backend.verifyError = _otpRejected;
      now = now.add(const Duration(minutes: 5));
      expect(
        await repo.verifyEmailCode('alice@id.test', '000000'),
        const IdResult.failed(IdError.codeInvalid),
      );
      expect(repo.current, const GuestSession());
    });

    test('expired code → codeExpired', () async {
      await repo.sendEmailCode('alice@id.test');
      backend.verifyError = _otpRejected;
      now = now.add(const Duration(hours: 1, minutes: 1));
      expect(
        await repo.verifyEmailCode('alice@id.test', '123456'),
        const IdResult.failed(IdError.codeExpired),
      );
    });

    test('a code not sent in this run is taken as expired', () async {
      backend.verifyError = _otpRejected;
      expect(
        await repo.verifyEmailCode('alice@id.test', '123456'),
        const IdResult.failed(IdError.codeExpired),
      );
    });

    test('the lifetime is configurable', () async {
      final short = BackendIdRepository(
        backend,
        clock: () => now,
        emailCodeLifetime: const Duration(minutes: 10),
      );
      addTearDown(short.dispose);
      await short.sendEmailCode('alice@id.test');
      backend.verifyError = _otpRejected;
      now = now.add(const Duration(minutes: 11));
      expect(
        await short.verifyEmailCode('alice@id.test', '123456'),
        const IdResult.failed(IdError.codeExpired),
      );
    });

    test('rate limited → rateLimited', () async {
      backend.sendError = const AuthApiException(
        'For security purposes, you can only request this after 0 seconds.',
        statusCode: '429',
        code: 'over_email_send_rate_limit',
      );
      expect(
        await repo.sendEmailCode('alice@id.test'),
        const IdResult.failed(IdError.rateLimited),
      );
      backend.verifyError = const AuthApiException(
        'Request rate limit reached',
        statusCode: '429',
        code: 'over_request_rate_limit',
      );
      expect(
        await repo.verifyEmailCode('alice@id.test', '123456'),
        const IdResult.failed(IdError.rateLimited),
      );
      expect(repo.current, const GuestSession());
    });

    test('offline → network', () async {
      backend.sendError = AuthRetryableFetchException(
        message: 'ClientException with SocketException: Failed host lookup',
      );
      expect(
        await repo.sendEmailCode('alice@id.test'),
        const IdResult.failed(IdError.network),
      );
      backend.verifyError = http.ClientException('Connection refused');
      expect(
        await repo.verifyEmailCode('alice@id.test', '123456'),
        const IdResult.failed(IdError.network),
      );
      expect(repo.current, const GuestSession());
    });
  });

  group('Google', () {
    setUp(() async {
      backend.restore();
      await settle();
    });

    test('Google success → signed in', () async {
      expect(await repo.signInWithGoogle(), const IdResult.ok());
      expect(repo.current, signedIn(const ProfileNone()));
    });

    test('Google cancelled → guest + cancelled', () async {
      backend.googleError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );
      expect(
        await repo.signInWithGoogle(),
        const IdResult.failed(IdError.cancelled),
      );
      expect(repo.current, const GuestSession());
    });

    test('Google not set up → googleUnavailable', () async {
      backend.googleError = const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
      );
      expect(
        await repo.signInWithGoogle(),
        const IdResult.failed(IdError.googleUnavailable),
      );
      expect(repo.current, const GuestSession());
    });

    test('the web redirect fallback leaves the session as it is', () async {
      backend.googleStart = GoogleSignInStart.redirecting;
      expect(await repo.signInWithGoogle(), const IdResult.ok());
      expect(repo.current, const GuestSession());
    });

    test(
      'a failed sign-in from the Google button → guest with a reason',
      () async {
        backend.backgroundSignInFails(
          const AuthApiException('Bad ID token', statusCode: '400'),
        );
        await settle();
        expect(repo.current, const GuestSession(reason: IdError.unknown));
      },
    );

    test(
      'a background error before the first auth event still shows',
      () async {
        // The web redirect's error can be replayed before the stored session
        // is known: the repository settles the session first.
        final early = BackendIdRepository(backend, clock: () => now);
        addTearDown(early.dispose);
        backend.backgroundSignInFails(
          const AuthApiException('server_error', statusCode: '400'),
        );
        await settle();
        expect(early.current, const GuestSession(reason: IdError.unknown));
      },
    );

    test('a repeated identical background failure is emitted again', () async {
      final seen = <Session>[];
      final sub = repo.sessions.listen(seen.add);
      addTearDown(sub.cancel);
      const failure = AuthApiException('Bad ID token', statusCode: '400');
      backend.backgroundSignInFails(failure);
      await settle();
      backend.backgroundSignInFails(failure);
      await settle();
      expect(seen, [
        const GuestSession(),
        const GuestSession(reason: IdError.unknown),
        const GuestSession(reason: IdError.unknown, notice: 1),
      ]);
    });

    test('closing the Google button popup is not an error', () async {
      backend.backgroundSignInFails(
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
      );
      await settle();
      expect(repo.current, const GuestSession());
    });
  });

  group('sign-out and session end', () {
    test('sign-out → guest', () async {
      giveProfile(alice, record('p-alice', 10001));
      await signInAsAlice();
      expect(await repo.signOut(), const IdResult.ok());
      expect(backend.calls, contains('signOut'));
      expect(repo.current, const GuestSession());
    });

    test('sign-out that fails on the server still ends as a guest', () async {
      await signInAsAlice();
      backend.signOutError = AuthRetryableFetchException();
      expect(await repo.signOut(), const IdResult.ok());
      expect(repo.current, const GuestSession());
    });

    test('token refresh failure → guest + sessionExpired, once', () async {
      await signInAsAlice();
      final seen = <Session>[];
      final sub = repo.sessions.listen(seen.add);
      addTearDown(sub.cancel);

      backend.endSession();
      await settle();
      expect(repo.current, const GuestSession(reason: IdError.sessionExpired));

      // More auth events while a guest: nothing new.
      backend.tokenRefreshed();
      await settle();
      expect(seen, [
        signedIn(const ProfileNone()),
        const GuestSession(reason: IdError.sessionExpired),
      ]);

      // The next change replaces the reason.
      await repo.verifyEmailCode('alice@id.test', '123456');
      await repo.signOut();
      expect(repo.current, const GuestSession());
    });

    test('a token refresh for the same user changes nothing', () async {
      await signInAsAlice();
      final callsBefore = backend.calls.length;
      backend.tokenRefreshed();
      await settle();
      expect(repo.current, signedIn(const ProfileNone()));
      expect(backend.calls, hasLength(callsBefore));
    });

    test(
      'another user signing in (another tab) replaces the session',
      () async {
        await signInAsAlice();
        backend.restore(bob);
        await settle();
        expect(repo.current, signedIn(const ProfileNone(), user: bob));
      },
    );

    test(
      'a session that ends during the read → guest + sessionExpired',
      () async {
        giveProfile(alice, record('p-alice', 10001));
        backend.gate = Completer<void>();
        await signInAsAlice();
        backend.endSession();
        backend.gate!.complete();
        await settle();
        expect(
          repo.current,
          const GuestSession(reason: IdError.sessionExpired),
        );
      },
    );

    test(
      'a read that fails because the session is gone → sessionExpired',
      () async {
        backend.gate = Completer<void>();
        await signInAsAlice();
        // The SDK drops the session and fails the read before its event.
        backend.user = null;
        backend.readError = const AuthApiException(
          'Invalid Refresh Token: Refresh Token Not Found',
          statusCode: '400',
          code: 'refresh_token_not_found',
        );
        backend.gate!.complete();
        await settle();
        expect(
          repo.current,
          const GuestSession(reason: IdError.sessionExpired),
        );
      },
    );

    test('sign-out during the read discards the read', () async {
      giveProfile(alice, record('p-alice', 10001));
      backend.gate = Completer<void>();
      await signInAsAlice();
      await repo.signOut();
      backend.gate!.complete();
      await settle();
      expect(repo.current, const GuestSession());
    });
  });

  group('refresh', () {
    test('refresh(): none → loaded (after registration)', () async {
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileNone()));

      final me = record('p-alice', 10001);
      giveProfile(alice, me);
      expect(await repo.refresh(), const IdResult.ok());
      expect(repo.current, signedIn(ProfileLoaded(profileOf(me))));
    });

    test('refresh keeps the shown profile until the new read is in', () async {
      await signInAsAlice();
      backend.gate = Completer<void>();
      final pending = repo.refresh();
      await settle();
      expect(repo.current, signedIn(const ProfileNone()));
      backend.gate!.complete();
      expect(await pending, const IdResult.ok());
    });

    test('profile read failure → failed(network), not none', () async {
      await signInAsAlice();
      backend.readError = http.ClientException('offline');
      expect(await repo.refresh(), const IdResult.failed(IdError.network));
      expect(repo.current, signedIn(const ProfileFailed(IdError.network)));
    });

    test('a server failure of the read → failed(unknown), not none', () async {
      backend.readError = const PostgrestException(
        message: 'not_authorized',
        code: '42501',
      );
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileFailed(IdError.unknown)));
    });

    test('retry from failed → loading → loaded', () async {
      backend.readError = http.ClientException('offline');
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileFailed(IdError.network)));

      final me = record('p-alice', 10001);
      giveProfile(alice, me);
      backend
        ..readError = null
        ..gate = Completer<void>();
      final pending = repo.refresh();
      await settle();
      expect(repo.current, signedIn(const ProfileLoading()));

      backend.gate!.complete();
      expect(await pending, const IdResult.ok());
      expect(repo.current, signedIn(ProfileLoaded(profileOf(me))));
    });

    test('refresh as a guest is a no-op', () async {
      backend.restore();
      await settle();
      expect(await repo.refresh(), const IdResult.ok());
      expect(backend.calls, isEmpty);
      expect(repo.current, const GuestSession());
    });
  });

  group('operator, wards, pending claim', () {
    test('operator flag on', () async {
      backend.operators.add(alice.id);
      await signInAsAlice();
      expect(repo.current, signedIn(const ProfileNone(), isOperator: true));
    });

    test('operator flag off (after refresh)', () async {
      backend.operators.add(alice.id);
      await signInAsAlice();
      backend.operators.clear();
      await repo.refresh();
      expect(repo.current, signedIn(const ProfileNone()));
    });

    test('wards listed, with the minor rule of the server', () async {
      giveProfile(alice, record('p-alice', 10001));
      backend.managed[alice.id] = const [
        ManagedPerson(personId: 'w-child', relation: WardRelation.parent),
        ManagedPerson(personId: 'w-adult', relation: WardRelation.coach),
        ManagedPerson(personId: 'w-flagged', relation: WardRelation.creator),
      ];
      final child = record(
        'w-child',
        10002,
        given: 'Аружан',
        birthDate: DateTime.utc(2015, 3, 1),
      );
      // A known birth date decides: an adult stays adult despite the flag.
      final adult = record(
        'w-adult',
        10003,
        given: 'Ерлан',
        birthDate: DateTime.utc(1950, 1, 1),
        isMinorProfile: true,
      );
      // No birth date: the flag decides.
      final flagged = record('w-flagged', 10004, isMinorProfile: true);
      for (final r in [child, adult, flagged]) {
        backend.records[r.personId] = r;
      }

      await signInAsAlice();
      final session = repo.current as SignedInSession;
      expect(session.wards, [
        Ward(
          personId: 'w-child',
          nysanaNo: 10002,
          names: child.names,
          isMinor: true,
          relation: WardRelation.parent,
        ),
        Ward(
          personId: 'w-adult',
          nysanaNo: 10003,
          names: adult.names,
          isMinor: false,
          relation: WardRelation.coach,
        ),
        Ward(
          personId: 'w-flagged',
          nysanaNo: 10004,
          names: flagged.names,
          isMinor: true,
          relation: WardRelation.creator,
        ),
      ]);
      expect(session.wards.first.nysanaNoText, 'KZ-10002');
      expect(session.profile, isA<ProfileLoaded>());
    });

    test('wards empty', () async {
      await signInAsAlice();
      expect((repo.current as SignedInSession).wards, isEmpty);
    });

    test('signed in without a profile carries the pending claim', () async {
      final claim = PendingClaim(
        id: 'req-1',
        personId: 'p-managed',
        createdAt: DateTime.utc(2026, 11, 16),
      );
      backend.claims[alice.id] = claim;
      await signInAsAlice();
      expect(repo.current, signedIn(ProfileNone(pendingClaim: claim)));
    });

    test('with a profile the pending claim is not read', () async {
      giveProfile(alice, record('p-alice', 10001));
      await signInAsAlice();
      expect(backend.calls.where((c) => c.startsWith('pendingClaim')), isEmpty);
    });
  });

  group('raw SDK messages never leave the package', () {
    const secret = 'RAW-SDK-MESSAGE-7f3a';

    test('an AuthException message appears nowhere', () async {
      final seen = <Session>[];
      final sub = repo.sessions.listen(seen.add);
      addTearDown(sub.cancel);
      backend.restore();
      await settle();

      backend.sendError = const AuthApiException(
        secret,
        statusCode: '400',
        code: 'something_new',
      );
      final sent = await repo.sendEmailCode('alice@id.test');
      backend.verifyError = const AuthApiException(secret, statusCode: '500');
      final verified = await repo.verifyEmailCode('alice@id.test', '123456');
      backend.backgroundSignInFails(const AuthApiException(secret));
      await settle();

      expect(sent, const IdResult.failed(IdError.unknown));
      expect(verified, const IdResult.failed(IdError.unknown));
      final everything = [sent, verified, repo.current, ...seen].join('\n');
      expect(everything, isNot(contains(secret)));
    });

    test('a read failure message appears nowhere', () async {
      backend.readError = const PostgrestException(message: secret);
      await signInAsAlice();
      expect(repo.current.toString(), isNot(contains(secret)));
      expect(repo.current, signedIn(const ProfileFailed(IdError.unknown)));
    });

    test('raw errors reach only the onError observer', () async {
      final observed = <Object>[];
      final observing = BackendIdRepository(
        backend,
        clock: () => now,
        onError: (e, _) => observed.add(e),
      );
      addTearDown(observing.dispose);
      backend.sendError = const AuthApiException(secret);
      await observing.sendEmailCode('alice@id.test');
      expect(observed.single.toString(), contains(secret));
    });
  });

  group('the sign-in result and overlapping reads', () {
    setUp(() async {
      backend.restore();
      await settle();
    });

    test('verify waits for a read that superseded its own', () async {
      final first = backend.gate = Completer<void>();
      var done = false;
      final verifying = repo
          .verifyEmailCode('alice@id.test', '123456')
          .whenComplete(() => done = true);
      await settle();
      expect(repo.current, signedIn(const ProfileLoading()));

      // A refresh supersedes the sign-in's own read. Only the first step of
      // each read waits: the sign-in's read can then finish on its own.
      final second = backend.gate = Completer<void>();
      final refreshing = repo.refresh();
      backend.gate = null;
      first.complete();
      await settle();
      expect(done, isFalse, reason: 'the newer read is still running');
      expect(repo.current, signedIn(const ProfileLoading()));

      final me = record('p-alice', 10001);
      giveProfile(alice, me);
      second.complete();
      expect(await verifying, const IdResult.ok());
      expect(repo.current, signedIn(ProfileLoaded(profileOf(me))));
      expect(await refreshing, const IdResult.ok());
    });

    test(
      'an older read finishing last does not overwrite a newer one',
      () async {
        await repo.verifyEmailCode('alice@id.test', '123456');
        expect(repo.current, signedIn(const ProfileNone()));

        final older = backend.gate = Completer<void>();
        final olderRead = repo.refresh();
        final newer = backend.gate = Completer<void>();
        final newerRead = repo.refresh();

        final newProfile = record('p-new', 10002, given: 'Новая');
        giveProfile(alice, newProfile);
        newer.complete();
        expect(await newerRead, const IdResult.ok());
        expect(repo.current, signedIn(ProfileLoaded(profileOf(newProfile))));

        // The older read now reads other data and finishes last.
        final oldProfile = record('p-old', 10003, given: 'Старая');
        giveProfile(alice, oldProfile);
        older.complete();
        await olderRead;
        await settle();
        expect(repo.current, signedIn(ProfileLoaded(profileOf(newProfile))));
      },
    );

    test('a sign-in whose session ends during the read returns '
        'sessionExpired', () async {
      final gate = backend.gate = Completer<void>();
      final verifying = repo.verifyEmailCode('alice@id.test', '123456');
      await settle();
      expect(repo.current, signedIn(const ProfileLoading()));

      backend.endSession();
      await settle();
      gate.complete();
      expect(await verifying, const IdResult.failed(IdError.sessionExpired));
      expect(repo.current, const GuestSession(reason: IdError.sessionExpired));
    });
  });

  group('sessions stream', () {
    test('emits the current session first, then each change once', () async {
      backend.restore();
      await settle();
      final seen = <Session>[];
      final sub = repo.sessions.listen(seen.add);
      addTearDown(sub.cancel);

      await repo.verifyEmailCode('alice@id.test', '123456');
      backend.tokenRefreshed();
      await settle();
      expect(seen, [
        const GuestSession(),
        signedIn(const ProfileLoading()),
        signedIn(const ProfileNone()),
      ]);
    });

    test('closes on dispose', () async {
      final done = Completer<void>();
      repo.sessions.listen(null, onDone: done.complete);
      await repo.dispose();
      await done.future;
    });
  });
}
