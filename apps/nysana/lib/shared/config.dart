import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where this build talks to, from `--dart-define` (or
/// `--dart-define-from-file=config/<name>.json`; see `config/example.json`).
///
/// Only the anon (publishable) key ever goes here: never a service-role
/// key, secret key or JWT secret.
@immutable
class AppConfig {
  const AppConfig({
    this.apiUrl = '',
    this.anonKey = '',
    this.googleWebClientId = '',
    this.googleIosClientId = '',
    this.oauthRedirectUrl = '',
    this.publicUrl = '',
  });

  /// The compile-time defines; each is empty when not given.
  const AppConfig.fromEnvironment()
    : apiUrl = _apiUrl,
      anonKey = _anonKey,
      googleWebClientId = _googleWebClientId,
      googleIosClientId = _googleIosClientId,
      oauthRedirectUrl = _oauthRedirectUrl,
      publicUrl = _publicUrl;

  static const String _apiUrl = String.fromEnvironment(
    'NYSANA_API_URL',
    defaultValue: '',
  );
  static const String _anonKey = String.fromEnvironment(
    'NYSANA_ANON_KEY',
    defaultValue: '',
  );
  static const String _googleWebClientId = String.fromEnvironment(
    'NYSANA_GOOGLE_WEB_CLIENT_ID',
    defaultValue: '',
  );
  static const String _googleIosClientId = String.fromEnvironment(
    'NYSANA_GOOGLE_IOS_CLIENT_ID',
    defaultValue: '',
  );
  static const String _oauthRedirectUrl = String.fromEnvironment(
    'NYSANA_OAUTH_REDIRECT_URL',
    defaultValue: '',
  );

  static const String _publicUrl = String.fromEnvironment(
    'NYSANA_PUBLIC_URL',
    defaultValue: '',
  );

  /// `NYSANA_API_URL`: the Supabase project URL.
  final String apiUrl;

  /// `NYSANA_ANON_KEY`: the anon (publishable) key.
  final String anonKey;

  /// `NYSANA_GOOGLE_WEB_CLIENT_ID`: the web OAuth client id (Google Cloud),
  /// used on the web and as the phones' server client id.
  final String googleWebClientId;

  /// `NYSANA_GOOGLE_IOS_CLIENT_ID`: the iOS OAuth client id (Google Cloud).
  final String googleIosClientId;

  /// Whether this build offers Google sign-in on [platform]. An iPhone
  /// needs its own client id too: without it Google's SDK stops the app,
  /// so the button is not shown and the email code is the way in.
  bool googleSignInOn(TargetPlatform platform, {bool isWeb = kIsWeb}) =>
      googleWebClientId.isNotEmpty &&
      (isWeb || platform != TargetPlatform.iOS || googleIosClientId.isNotEmpty);

  /// `NYSANA_OAUTH_REDIRECT_URL`: where Google's page returns to on the web;
  /// empty means the app's own origin.
  final String oauthRedirectUrl;

  /// `NYSANA_PUBLIC_URL`: the web app's address that profile links and QR
  /// codes point to (`<publicUrl>/p/KZ-10001`); empty means the web app's
  /// own origin, and no link at all on a phone.
  final String publicUrl;

  /// The public page of Nysana ID [number] as a full address, or null when
  /// this build knows no web address to point to. [webOrigin] is the
  /// running web app's origin (null off the web).
  Uri? publicProfileUri(String numberText, {String? webOrigin}) =>
      _publicPage('p/$numberText', webOrigin: webOrigin);

  /// The address that takes a profile by its one-time [code]
  /// (`<publicUrl>/c/ABCDEFGHJK`, the dash dropped), or null as for
  /// [publicProfileUri].
  Uri? claimUri(String code, {String? webOrigin}) =>
      _publicPage('c/${code.replaceAll('-', '')}', webOrigin: webOrigin);

  Uri? _publicPage(String page, {String? webOrigin}) {
    final base = Uri.tryParse(
      publicUrl.isNotEmpty ? publicUrl : webOrigin ?? '',
    );
    if (base == null ||
        !(base.scheme == 'http' || base.scheme == 'https') ||
        base.host.isEmpty) {
      return null;
    }
    final path = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$path/$page', query: null, fragment: null);
  }

  /// Whether the build can reach a server: an absolute `http`/`https`
  /// [apiUrl] with a host, and an [anonKey]. Unconfigured builds (CI, a
  /// build without defines) run as a guest-only shell.
  bool get isConfigured {
    final uri = Uri.tryParse(apiUrl);
    return uri != null &&
        uri.isAbsolute &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty &&
        anonKey.isNotEmpty;
  }
}

/// This build's [AppConfig]. Tests override it.
final appConfigProvider = Provider<AppConfig>(
  (ref) => const AppConfig.fromEnvironment(),
  name: 'appConfigProvider',
);
