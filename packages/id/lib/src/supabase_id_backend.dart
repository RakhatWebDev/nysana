import 'dart:async';

import 'package:google_sign_in/google_sign_in.dart'
    show GoogleSignInException, GoogleSignInExceptionCode;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'google/google_auth_adapter.dart';
import 'id_backend.dart';
import 'session.dart';

/// [IdBackend] over a [SupabaseClient]: Supabase Auth and the Nysana ID
/// reads of `20261117000100_nysana_id.sql` (authenticated, under RLS).
///
/// Takes a ready client: the app initialises Supabase and reads its
/// configuration (`--dart-define`), never this package. [dispose] leaves the
/// client to its owner.
final class SupabaseIdBackend implements IdBackend {
  /// [oauthRedirectTo]: where Google's page returns to on the web redirect
  /// fallback (the app's URL; Supabase's site URL when null).
  /// [googleSignOutTimeout] bounds Google's best-effort sign-out.
  SupabaseIdBackend(
    SupabaseClient client,
    GoogleAuthAdapter google, {
    String? oauthRedirectTo,
    Duration googleSignOutTimeout = const Duration(seconds: 3),
  }) : _client = client,
       _google = google,
       _oauthRedirectTo = oauthRedirectTo,
       _googleSignOutTimeout = googleSignOutTimeout {
    _googleSub = google.credentials.listen(
      (credential) => _signInWith(
        credential,
      ).then<void>((_) {}, onError: (Object e) => _background.add(e)),
      onError: (Object e) => _background.add(e),
    );
  }

  final SupabaseClient _client;
  final GoogleAuthAdapter _google;
  final String? _oauthRedirectTo;
  final Duration _googleSignOutTimeout;
  final _authEvents = StreamController<void>.broadcast();
  final _background = StreamController<Object>.broadcast();
  late final StreamSubscription<GoogleCredential> _googleSub;
  StreamSubscription<AuthState>? _authSub;

  GoTrueClient get _auth => _client.auth;

  @override
  IdUser? get currentUser => switch (_auth.currentSession?.user) {
    final User user => IdUser(id: user.id, email: user.email),
    null => null,
  };

  /// One event on listen, then one per auth event. `onAuthStateChange`
  /// replays its latest event to every new listener; the repository re-reads
  /// [currentUser] each time, so that is harmless.
  @override
  Stream<void> get authChanges => Stream<void>.multi((listener) {
    _listenToAuth();
    listener.add(null);
    final sub = _authEvents.stream.listen(listener.add, onDone: listener.close);
    listener.onCancel = sub.cancel;
  });

  /// Failures from the Google-rendered button, and the errors
  /// `onAuthStateChange` carries apart from the SDK's own refresh retries:
  /// on the web, supabase_flutter reports a failed redirect return there
  /// (`?error=...` in the URL, a failed PKCE code exchange) and nowhere else.
  @override
  Stream<Object> get backgroundSignInErrors => Stream<Object>.multi((listener) {
    _listenToAuth();
    final sub = _background.stream.listen(listener.add, onDone: listener.close);
    listener.onCancel = sub.cancel;
  });

  /// One subscription to `onAuthStateChange` for the backend's life, made
  /// when the repository first listens, so that it gets a redirect error the
  /// subject replays.
  void _listenToAuth() => _authSub ??= _auth.onAuthStateChange.listen(
    (_) => _authEvents.add(null),
    onError: _onAuthError,
  );

  void _onAuthError(Object error) {
    // A refresh the SDK retries; a session it gives up on arrives as
    // `signedOut`.
    if (error is AuthRetryableFetchException) return;
    // The subject replays its latest event, an error included, to every new
    // listener. The first backend over a client must see a replayed
    // redirect error: Supabase.initialize handled the return before the app
    // built the repository. A backend made later over the same client would
    // get the same error object again, as a stale banner. So each client
    // remembers the error already forwarded, and an identical replay is
    // dropped.
    if (identical(_forwardedAuthError[_auth], error)) return;
    _forwardedAuthError[_auth] = error;
    _background.add(error);
  }

  @override
  Future<void> sendEmailCode(String email) =>
      _auth.signInWithOtp(email: email, shouldCreateUser: true);

  @override
  Future<void> verifyEmailCode(String email, String code) =>
      _auth.verifyOTP(email: email, token: code, type: OtpType.email);

  @override
  Future<GoogleSignInStart> signInWithGoogle() async =>
      _signInWith(await _google.authenticate());

  Future<GoogleSignInStart> _signInWith(GoogleCredential credential) async {
    switch (credential) {
      case GoogleIdToken(:final idToken, :final accessToken):
        await _auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: idToken,
          accessToken: accessToken,
        );
        return GoogleSignInStart.signedIn;
      case GoogleRedirect():
        final opened = await _auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: _oauthRedirectTo,
        );
        if (!opened) {
          throw const GoogleSignInException(
            code: GoogleSignInExceptionCode.uiUnavailable,
            description: 'could not open the Google sign-in page',
          );
        }
        return GoogleSignInStart.redirecting;
    }
  }

  /// Supabase first: its local session goes even when the server call
  /// fails. Google's sign-out is best effort and bounded, so no adapter can
  /// block sign-out.
  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } finally {
      try {
        await _google.signOut().timeout(_googleSignOutTimeout);
      } catch (_) {
        // Nothing to do: the Supabase session is what signs the person in.
      }
    }
  }

  @override
  Future<String?> ownPersonId(String userId) async {
    final row = await _retried(
      () => _client
          .from('app_user')
          .select('person_id')
          .eq('id', userId)
          .maybeSingle(),
    );
    return row?['person_id'] as String?;
  }

  @override
  Future<List<PersonRecord>> people(List<String> ids) async {
    final peopleRead = Future.wait([
      for (final id in ids)
        _retried(
          () => _client.rpc<Map<String, dynamic>>(
            'person_full',
            params: {'p_id': id},
          ),
        ),
    ]);
    final namesRead = _retried(
      () => _client
          .from('person_name')
          .select('person_id, locale, family_name, given_name, patronymic')
          .inFilter('person_id', ids),
    );
    final rows = await peopleRead;
    final names = await namesRead;
    return [
      for (final row in rows)
        _personRecord(row, [
          for (final n in names)
            if (n['person_id'] == row['id']) n,
        ]),
    ];
  }

  @override
  Future<List<ManagedPerson>> managedPeople(String userId) async {
    final rows = await _retried(
      () => _client
          .from('person_manager')
          .select('person_id, relation')
          .eq('user_id', userId)
          .isFilter('ended_at', null)
          .order('created_at', ascending: true)
          .order('id', ascending: true),
    );
    return [
      for (final r in rows)
        ManagedPerson(
          personId: r['person_id'] as String,
          relation: WardRelation.values.byName(r['relation'] as String),
        ),
    ];
  }

  @override
  Future<bool> isOperator(String userId) async {
    final row = await _retried(
      () => _client
          .from('platform_staff')
          .select('role')
          .eq('user_id', userId)
          .eq('role', 'operator')
          .maybeSingle(),
    );
    return row != null;
  }

  @override
  Future<PendingClaim?> pendingClaim(String userId) async {
    final row = await _retried(
      () => _client
          .from('profile_request')
          .select('id, person_id, created_at')
          .eq('requested_by', userId)
          .eq('kind', 'claim_profile')
          .eq('status', 'pending')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle(),
    );
    if (row == null) return null;
    return PendingClaim(
      id: row['id'] as String,
      personId: row['person_id'] as String,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }

  @override
  Future<void> dispose() async {
    await _googleSub.cancel();
    await _authSub?.cancel();
    await _authEvents.close();
    await _background.close();
  }
}

/// Per auth client, the last stream error a backend forwarded (see
/// `_onAuthError`). It lives and goes with the client.
final _forwardedAuthError = Expando<Object>('forwarded auth error');

/// PostgREST can reject a token GoTrue has just issued as "JWT issued at
/// future" (PGRST303). On the local stack, one of three parallel reads with
/// the same fresh token failed so, and the same request a moment later
/// passed. Such a read is retried once.
Future<T> _retried<T>(Future<T> Function() read) async {
  try {
    return await read();
  } on PostgrestException catch (e) {
    if (!_issuedAtFuture(e)) rethrow;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return read();
  }
}

/// `maybeSingle()` reports a PostgREST error as code 401 with the raw JSON
/// body as the message.
bool _issuedAtFuture(PostgrestException e) =>
    e.code == 'PGRST303' || e.message.contains('"PGRST303"');

PersonRecord _personRecord(
  Map<String, dynamic> p,
  List<Map<String, dynamic>> names,
) {
  NameForm? form(String locale) {
    for (final n in names) {
      if (n['locale'] == locale) {
        return NameForm(
          familyName: n['family_name'] as String,
          givenName: n['given_name'] as String,
          patronymic: n['patronymic'] as String?,
        );
      }
    }
    return null;
  }

  final birthDate = p['birth_date'] as String?;
  return PersonRecord(
    personId: p['id'] as String,
    nysanaNo: (p['nysana_no'] as num).toInt(),
    names: PersonNames(
      base: NameForm(
        familyName: p['family_name'] as String,
        givenName: p['given_name'] as String,
        patronymic: p['patronymic'] as String?,
      ),
      kk: form('kk'),
      ru: form('ru'),
      latin: p['latin_name'] as String?,
      order: p['name_order'] == 'given_family'
          ? NameOrder.givenFamily
          : NameOrder.familyGiven,
    ),
    sex: switch (p['sex']) {
      'm' => PersonSex.male,
      'f' => PersonSex.female,
      _ => null,
    },
    country: p['country'] as String?,
    birthDate: birthDate == null ? null : _date(birthDate),
    isMinorProfile: p['is_minor_profile'] as bool? ?? false,
  );
}

DateTime _date(String iso) {
  final d = DateTime.parse(iso);
  return DateTime.utc(d.year, d.month, d.day);
}
