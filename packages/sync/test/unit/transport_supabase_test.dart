import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nysana_sync/nysana_sync.dart';
import 'package:supabase/supabase.dart';
import 'package:test/test.dart';

/// Разбор ошибок вызова транспорта Supabase (I2): что считается сбоем сети
/// или временной недоступностью сервера ([TransportUnavailable]), что —
/// истёкшей сессией, а что возвращается вызывающему как есть.
void main() {
  Future<Object> failWith(Object error) async {
    try {
      await SupabaseTransport.guard<void>('u1', () async => throw error);
    } on Object catch (e) {
      return e;
    }
    fail('guard did not throw');
  }

  PostgrestException pg(String code, [String message = 'm']) =>
      PostgrestException(message: message, code: code);

  test(
    'transient PostgREST and Postgres codes mean "try again later"',
    () async {
      for (final code in [
        // PostgREST: нет соединения с базой, пул, схема ещё не загружена.
        'PGRST000', 'PGRST001', 'PGRST002', 'PGRST003',
        // Postgres: класс 08 (соединение), класс 53 (ресурсы).
        '08000', '08003', '08006', '08001', '08004', '08P01',
        '53000', '53100', '53200', '53300', '53400',
        // Остановка сервера / администратором / аварийно.
        '57P01', '57P02', '57P03',
        // Уже было: отмена по таймауту, блокировка, взаимоблокировка.
        '57014', '55P03', '40P01',
        // Нет структурного ответа — HTTP-статус 5xx.
        '502', '503',
      ]) {
        expect(
          await failWith(pg(code)),
          isA<TransportUnavailable>(),
          reason: code,
        );
      }
    },
  );

  test('real database errors are passed on, not read as offline', () async {
    for (final code in [
      '42501',
      '22023',
      '23505',
      'P0001',
      '57P04',
      '42883',
      'PGRST004',
      'PGRST100',
      '404',
      '409',
    ]) {
      final e = await failWith(pg(code));
      expect(e, isA<PostgrestException>(), reason: code);
      expect((e as PostgrestException).code, code);
    }
  });

  test('an expired JWT is a session problem', () async {
    expect(await failWith(pg('PGRST301')), isA<SessionExpired>());
    expect(await failWith(pg('PGRST303')), isA<SessionExpired>());
    expect(await failWith(pg('401', 'JWT expired')), isA<SessionExpired>());
    expect(
      await failWith(AuthException('invalid refresh token')),
      isA<SessionExpired>(),
    );
  });

  test('network failures are offline', () async {
    expect(
      await failWith(const SocketException('down')),
      isA<TransportUnavailable>(),
    );
    expect(
      await failWith(TimeoutException('slow')),
      isA<TransportUnavailable>(),
    );
    expect(await failWith(StateError('bug')), isA<StateError>());
  });

  test('the session of a JWT is read from its payload (I4)', () {
    String jwt(Map<String, Object?> payload) => [
      'eyJhbGciOiJIUzI1NiJ9',
      base64Url.encode(utf8.encode(jsonEncode(payload))).replaceAll('=', ''),
      'sig',
    ].join('.');
    expect(
      SupabaseTransport.sessionIdOfJwt(jwt({'sub': 'u', 'session_id': 's1'})),
      's1',
    );
    expect(SupabaseTransport.sessionIdOfJwt(jwt({'sub': 'u'})), isNull);
    expect(SupabaseTransport.sessionIdOfJwt('not a jwt'), isNull);
    expect(SupabaseTransport.sessionIdOfJwt('a.%%%.c'), isNull);
  });
}
