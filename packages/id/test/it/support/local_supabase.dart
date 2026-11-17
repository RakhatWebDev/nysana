import 'dart:convert';
import 'dart:io';

import 'package:nysana_id/nysana_id.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The local Supabase stack (`npx supabase start` WITH Mailpit): address and
/// keys from the environment (`NYSANA_API_URL`, `NYSANA_ANON_KEY`,
/// `NYSANA_SERVICE_ROLE_KEY`, `NYSANA_MAILPIT_URL`) or from
/// `npx supabase status -o env` at the repository root (as packages/sync's
/// integration tests).
final class LocalSupabase {
  LocalSupabase._(this.url, this.anonKey, this.serviceKey, this.mailpitUrl);

  final String url;
  final String anonKey;
  final String serviceKey;
  final String mailpitUrl;
  final _http = HttpClient();

  static Future<LocalSupabase> open() async {
    var env = Platform.environment;
    if (env['NYSANA_API_URL'] == null) {
      final r = await Process.run(
        'npx',
        ['supabase', 'status', '-o', 'env'],
        workingDirectory: '../..',
        runInShell: Platform.isWindows,
      );
      env = {
        for (final line in LineSplitter.split(r.stdout as String))
          if (line.contains('='))
            'NYSANA_${line.substring(0, line.indexOf('='))}': line
                .substring(line.indexOf('=') + 1)
                .replaceAll('"', ''),
      };
    }
    return LocalSupabase._(
      env['NYSANA_API_URL']!,
      env['NYSANA_ANON_KEY']!,
      env['NYSANA_SERVICE_ROLE_KEY']!,
      env['NYSANA_MAILPIT_URL'] ?? 'http://127.0.0.1:54324',
    );
  }

  void close() => _http.close();

  /// A client as the app has one: PKCE flow (supabase_flutter's default),
  /// with an in-memory store instead of shared preferences.
  SupabaseClient client() => SupabaseClient(
    url,
    anonKey,
    authOptions: AuthClientOptions(
      autoRefreshToken: false,
      pkceAsyncStorage: _MemoryStorage(),
    ),
  );

  /// The 6-digit code of the latest sign-in email to [email], from Mailpit's
  /// HTTP API. Waits for the email to arrive.
  Future<String> emailCode(String email) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      final found = await _getJson(
        '$mailpitUrl/api/v1/search?query=${Uri.encodeQueryComponent('to:"$email"')}',
      );
      final messages = found['messages'] as List<Object?>;
      if (messages.isNotEmpty) {
        final id = (messages.first! as Map<String, Object?>)['ID']! as String;
        final message = await _getJson('$mailpitUrl/api/v1/message/$id');
        final code = RegExp(
          r'\b(\d{6})\b',
        ).firstMatch(message['Text']! as String)?.group(1);
        if (code != null) return code;
        throw StateError('no 6-digit code in the email to $email');
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    throw StateError(
      'no email to $email in Mailpit ($mailpitUrl): is the stack running '
      'with Mailpit?',
    );
  }

  /// Makes [user] a platform operator (service role, past RLS), as the
  /// owner's out-of-repo seed does for the first administrator.
  Future<void> makeOperator(IdUser user) async {
    final req = await _http.postUrl(Uri.parse('$url/rest/v1/platform_staff'));
    req.headers
      ..set('apikey', serviceKey)
      ..set('authorization', 'Bearer $serviceKey')
      ..contentType = ContentType.json;
    req.write(jsonEncode({'user_id': user.id, 'role': 'operator'}));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) throw StateError('platform_staff: $body');
  }

  Future<Map<String, Object?>> _getJson(String uri) async {
    final req = await _http.getUrl(Uri.parse(uri));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode >= 300) throw StateError('$uri: $body');
    return jsonDecode(body) as Map<String, Object?>;
  }
}

final class _MemoryStorage extends GotrueAsyncStorage {
  final _items = <String, String>{};

  @override
  Future<String?> getItem({required String key}) async => _items[key];

  @override
  Future<void> setItem({required String key, required String value}) async =>
      _items[key] = value;

  @override
  Future<void> removeItem({required String key}) async => _items.remove(key);
}

/// No Google here: the integration test covers the email flow.
final class NoGoogle implements GoogleAuthAdapter {
  @override
  Future<GoogleCredential> authenticate() =>
      throw UnsupportedError('no Google in the integration test');

  @override
  Stream<GoogleCredential> get credentials => const Stream.empty();

  @override
  Future<void> signOut() async {}
}
