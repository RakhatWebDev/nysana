import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/shared/config.dart';

void main() {
  group('AppConfig.googleSignInOn', () {
    const web = AppConfig(googleWebClientId: 'web');
    const both = AppConfig(googleWebClientId: 'web', googleIosClientId: 'ios');

    test('an iPhone needs its own client id as well', () {
      expect(web.googleSignInOn(TargetPlatform.iOS), isFalse);
      expect(both.googleSignInOn(TargetPlatform.iOS), isTrue);
    });

    test('Android and the web (an iPhone browser too) need the web id', () {
      expect(web.googleSignInOn(TargetPlatform.android), isTrue);
      expect(web.googleSignInOn(TargetPlatform.iOS, isWeb: true), isTrue);
      expect(
        const AppConfig(
          googleIosClientId: 'ios',
        ).googleSignInOn(TargetPlatform.iOS),
        isFalse,
      );
    });
  });

  group('AppConfig.isConfigured', () {
    test('an absolute http or https URL with a host and an anon key', () {
      expect(
        const AppConfig(
          apiUrl: 'http://127.0.0.1:54321',
          anonKey: 'anon',
        ).isConfigured,
        isTrue,
      );
      expect(
        const AppConfig(
          apiUrl: 'https://abc.supabase.co',
          anonKey: 'anon',
        ).isConfigured,
        isTrue,
      );
      expect(
        const AppConfig(
          apiUrl: 'HTTPS://abc.supabase.co',
          anonKey: 'anon',
        ).isConfigured,
        isTrue,
      );
    });

    test('not without an anon key', () {
      expect(
        const AppConfig(apiUrl: 'https://abc.supabase.co').isConfigured,
        isFalse,
      );
    });

    test('not without a usable URL', () {
      for (final url in [
        '',
        'abc.supabase.co',
        '127.0.0.1:54321',
        'localhost:54321',
        'ftp://abc.supabase.co',
        'http://',
        'https:///rest',
        '/relative/path',
        'not a url',
        'http://[broken',
      ]) {
        expect(
          AppConfig(apiUrl: url, anonKey: 'anon').isConfigured,
          isFalse,
          reason: url,
        );
      }
    });

    test('the defaults (no --dart-define) are unconfigured', () {
      const config = AppConfig.fromEnvironment();
      expect(config.apiUrl, isEmpty);
      expect(config.anonKey, isEmpty);
      expect(config.googleWebClientId, isEmpty);
      expect(config.oauthRedirectUrl, isEmpty);
      expect(config.isConfigured, isFalse);
      expect(const AppConfig().isConfigured, isFalse);
    });
  });

  group('claimUri', () {
    test('the public address with /c/ and the code without the dash', () {
      expect(
        const AppConfig(
          publicUrl: 'https://nysana-live.pages.dev/',
        ).claimUri('ABCDE-FGHJK').toString(),
        'https://nysana-live.pages.dev/c/ABCDEFGHJK',
      );
    });

    test('falls back to the web origin, none off the web', () {
      expect(
        const AppConfig()
            .claimUri('ABCDE-FGHJK', webOrigin: 'http://localhost:3000')
            .toString(),
        'http://localhost:3000/c/ABCDEFGHJK',
      );
      expect(const AppConfig().claimUri('ABCDE-FGHJK'), isNull);
    });
  });
}
