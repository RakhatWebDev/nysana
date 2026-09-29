import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' show ClientException;
import 'package:supabase/supabase.dart';

import 'export.dart';
import 'model.dart';
import 'screen_status.dart';
import 'session.dart';
import 'transport.dart';

/// [SyncTransport] через пакет `supabase` (чистый Dart): Auth, RPC приёма и
/// получения, чтение области и прав через PostgREST под RLS, служебный канал
/// турнира через Realtime (§2 `transport_supabase`).
///
/// Сессия текущего автора — клиент, в который вошло приложение
/// ([attach]). Сессии сохранённых авторов общего планшета транспорт
/// поднимает сам из [SessionVault] (секрет — [secretOf]) и после обновления
/// кладёт новый секрет обратно: refresh-токен одноразовый.
final class SupabaseTransport implements SyncTransport {
  SupabaseTransport({
    required this.url,
    required this.anonKey,
    required SessionVault vault,
  }) : _vault = vault;

  final String url;
  final String anonKey;
  final SessionVault _vault;
  final Map<String, SupabaseClient> _clients = {};
  final Set<String> _owned = {};
  String? _signalUser;

  /// Открытые подписки на служебный канал: при смене пользователя
  /// ([attach]) канал переоткрывается от имени нового.
  final List<_Signals> _subscriptions = [];

  /// Секрет сессии клиента для [SessionVault] (`Sessions.switchTo`).
  static String secretOf(SupabaseClient client) {
    final s = client.auth.currentSession;
    if (s == null) throw StateError('client has no session');
    return jsonEncode(s.toJson());
  }

  /// Клиент, в который вошёл [userId]: через него идут его запросы и канал.
  ///
  /// Общий планшет может передать один и тот же объект [client] от одного
  /// автора другому (вход B поверх ещё не отсоединённого A, §5): запись A
  /// на этот же объект больше не его сессия и не должна больше
  /// использоваться для его отправки, иначе очередь A ушла бы на сервер как
  /// B и была бы отклонена `not_authorized` навсегда (C1). Любой другой
  /// автор, сейчас указывающий на этот же экземпляр, отвязывается —
  /// `_client` затем поднимет его настоящую сессию из [SessionVault].
  void attach(String userId, SupabaseClient client) {
    for (final other in [
      for (final e in _clients.entries)
        if (e.key != userId && identical(e.value, client)) e.key,
    ]) {
      _clients.remove(other);
      _owned.remove(other);
    }
    _clients[userId] = client;
    _owned.remove(userId);
    _signalUser = userId;
    for (final s in _subscriptions) {
      unawaited(s.reopen(client));
    }
  }

  /// Закрывает клиентов, поднятых из сохранённых сессий.
  Future<void> close() async {
    for (final id in _owned) {
      await _clients.remove(id)?.dispose();
    }
    _owned.clear();
  }

  Future<SupabaseClient> _client(String userId) async {
    final known = _clients[userId];
    if (known != null && _sessionUserId(known) == userId) return known;
    if (known != null) {
      // The client last attached for `userId` now holds someone else's
      // session (defence in depth alongside `attach`'s own cleanup, e.g. if
      // the app signed a different author into it directly, §5). Sending
      // under it would submit this author's queue authenticated as whoever
      // the client now is; the server would reject it `not_authorized` and a
      // blind ack would lose the data (C1). Fall back to this author's own
      // saved session instead of trusting the stale mapping.
      _clients.remove(userId);
      _owned.remove(userId);
    }
    final secret = await _vault.load(userId);
    if (secret == null) throw SessionExpired(userId);
    final c = SupabaseClient(
      url,
      anonKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    try {
      await c.auth.recoverSession(secret);
    } on AuthException {
      await c.dispose();
      throw SessionExpired(userId);
    } on Object catch (e) {
      await c.dispose();
      throw _network(e) ?? e;
    }
    _clients[userId] = c;
    _owned.add(userId);
    await _keep(userId, c);
    return c;
  }

  /// Новый секрет сохранённой сессии — обратно в хранилище.
  Future<void> _keep(String userId, SupabaseClient c) async {
    if (_owned.contains(userId) && c.auth.currentSession != null) {
      await _vault.save(userId, secretOf(c));
    }
  }

  /// Пользователь, чья сессия сейчас в клиенте — `null`, если он не вошёл.
  static String? _sessionUserId(SupabaseClient c) =>
      c.auth.currentSession?.user.id;

  /// Ответ, полученный через [c] за [userId], — ещё его: если за время
  /// запроса в общий клиент вошёл другой, ответ мог прийти под чужой
  /// сессией и ему не доверяют ([TransportUnavailable] — повтор позже
  /// через собственную сессию [userId]).
  static void _ensureStill(SupabaseClient c, String userId, String what) {
    if (_sessionUserId(c) != userId) {
      throw TransportUnavailable(
        'the shared client changed session while $what for $userId',
      );
    }
  }

  @override
  Future<String?> sessionId(String userId) async {
    final known = _clients[userId];
    String? token;
    if (known != null && _sessionUserId(known) == userId) {
      token = known.auth.currentSession?.accessToken;
    } else {
      final secret = await _vault.load(userId);
      if (secret != null) {
        try {
          token =
              (jsonDecode(secret) as Map<String, dynamic>)['access_token']
                  as String?;
        } on Object {
          token = null;
        }
      }
    }
    return token == null ? null : sessionIdOfJwt(token);
  }

  /// `session_id` из полезной нагрузки JWT (без проверки подписи — только
  /// чтобы узнать сессию; проверяет сервер). `null` — нет или не читается.
  static String? sessionIdOfJwt(String jwt) {
    final parts = jwt.split('.');
    if (parts.length != 3) return null;
    try {
      final payload = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      return switch (payload) {
        {'session_id': final String s} when s.isNotEmpty => s,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  static TransportUnavailable? _network(Object e) => switch (e) {
    SocketException() ||
    ClientException() ||
    TimeoutException() ||
    HandshakeException() => TransportUnavailable('$e'),
    _ => null,
  };

  /// Временные ошибки: вызов безопасно повторить позже.
  /// PostgREST: `PGRST000` (нет соединения с базой), `PGRST001` (внутренняя
  /// ошибка соединения), `PGRST002` (кэш схемы не загружен), `PGRST003`
  /// (таймаут пула). Postgres: отмена по таймауту, блокировка,
  /// взаимоблокировка, остановка сервера (`57P01`–`57P03`); классы `08`
  /// (соединение) и `53` (нехватка ресурсов) — [_transientClasses].
  static const _transientCodes = {
    'PGRST000',
    'PGRST001',
    'PGRST002',
    'PGRST003',
    '57014',
    '55P03',
    '40P01',
    '57P01',
    '57P02',
    '57P03',
  };
  static const _transientClasses = {'08', '53'};

  /// Ошибки вызова от имени [userId]: сеть, 5xx и временные коды сервера —
  /// [TransportUnavailable], истёкший JWT — [SessionExpired], остальное —
  /// как есть.
  static Future<T> guard<T>(String userId, Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST301' ||
          e.code == 'PGRST303' ||
          e.message.contains('JWT expired')) {
        throw SessionExpired(userId);
      }
      // `e.code` is the *database* error code for a structured
      // Postgrest/Postgres error (`42501`, `23505`, `55P03`, a 5-character
      // SQLSTATE) — never an HTTP status, and most of them parse as numbers
      // well past 500 by coincidence (I2). Only when Postgrest itself could
      // not produce that structured body does the client library fall back
      // to the raw HTTP status as `code`, always a bare 3-digit number — that
      // is the one numeric case that really means "server/network trouble".
      // Transient codes that make the whole call safe to retry are named
      // explicitly (or by SQLSTATE class), not guessed by parsing digits.
      final code = e.code;
      final httpStatus = code != null && code.length == 3
          ? int.tryParse(code)
          : null;
      if ((httpStatus != null && httpStatus >= 500) ||
          _transientCodes.contains(code) ||
          (code != null &&
              code.length == 5 &&
              _transientClasses.contains(code.substring(0, 2)))) {
        throw TransportUnavailable('$code: ${e.message}');
      }
      rethrow;
    } on AuthException {
      throw SessionExpired(userId);
    } on Object catch (e) {
      throw _network(e) ?? e;
    }
  }

  @override
  Future<List<SubmitResult>> submit(
    String authorUserId,
    List<Map<String, Object?>> envelopes,
  ) async {
    final c = await _client(authorUserId);
    final rows = await guard(
      authorUserId,
      () =>
          c.rpc<List<dynamic>>('submit_events', params: {'p_batch': envelopes}),
    );
    // Проверка в `_client` — только в момент выбора клиента: supabase-dart
    // читает токен при отправке (и может его обновить), так что вход
    // другого автора в тот же клиент между ними отправил бы пачку под его
    // личностью, и `rejected: not_authorized` записался бы навсегда (C1).
    // Если сессия клиента после ответа уже не автора пачки — ответу не
    // доверяем: пачка остаётся в очереди, следующий заход пойдёт через
    // собственную сессию автора. Повтор безопасен: принятое вернётся как
    // `duplicate` с исходным статусом.
    _ensureStill(c, authorUserId, 'sending the batch');
    return [
      for (final r in rows) SubmitResult((r as Map).cast<String, Object?>()),
    ];
  }

  @override
  Future<bool> refreshSession(String userId) async {
    final SupabaseClient c;
    try {
      c = await _client(userId);
    } on SessionExpired {
      return false;
    }
    try {
      await c.auth.refreshSession();
    } on AuthException {
      return false;
    } on Object catch (e) {
      throw _network(e) ?? e;
    }
    await _keep(userId, c);
    return true;
  }

  @override
  Future<EventsPage> eventsSince(
    String userId,
    String tournamentId,
    SyncCursor after, {
    int limit = 1000,
  }) async {
    final c = await _client(userId);
    final rows = await guard(
      userId,
      () => c.rpc<List<dynamic>>(
        'events_since',
        params: {
          'p_tournament': tournamentId,
          'p_after_tx': after.effTx,
          'p_after_seq': after.effSeq,
          'p_after_own_seq': after.ownSeq,
          'p_limit': limit,
        },
      ),
    );
    // Страница, прочитанная под чужой сессией (вход другого автора в тот же
    // клиент во время запроса), — видимость того автора: курсором этого она
    // двигаться не должна. Получатель отбрасывает её до putEvents.
    _ensureStill(c, userId, 'reading events');
    if (rows.isEmpty) return EventsPage.empty;
    SyncCursor? last;
    final events = <ServerEvent>[];
    for (final raw in rows) {
      final r = (raw as Map).cast<String, Object?>();
      final cursor = SyncCursor(
        r['tx_id']! as String,
        (r['seq']! as num).toInt(),
        (r['own_seq']! as num).toInt(),
      );
      last = cursor;
      if (r['event_id'] == null) continue; // маркер
      events.add(
        ServerEvent(
          eventId: r['event_id']! as String,
          cursor: cursor,
          type: r['type']! as String,
          stageId: r['stage_id']! as String,
          unitId: r['unit_id'] as String?,
          side: (r['side'] as num?)?.toInt(),
          level: r['level']! as String,
          authorPersonId: r['author_person_id']! as String,
          onBehalfOfPersonId: r['on_behalf_of_person_id'] as String?,
          source: r['source']! as String,
          payload: ((r['payload'] ?? const <String, Object?>{}) as Map)
              .cast<String, Object?>(),
          supersedesEventId: r['supersedes_event_id'] as String?,
          effectiveAt: DateTime.parse(r['effective_at']! as String).toUtc(),
          unitEventNo: (r['unit_event_no'] as num?)?.toInt(),
          stageEventNo: (r['stage_event_no'] as num?)?.toInt(),
          stageEventNoSeen: (r['stage_event_no_seen'] as num?)?.toInt(),
        ),
      );
    }
    return EventsPage(events, last);
  }

  @override
  Future<String> registerDevice(
    String userId,
    String label,
    String platform, {
    required String signingKey,
  }) async {
    final c = await _client(userId);
    try {
      return await guard(
        userId,
        () => c.rpc<String>(
          'register_device',
          params: {
            'p_label': label,
            'p_platform': platform,
            'p_signing_key': signingKey,
          },
        ),
      );
    } on PostgrestException catch (e) {
      // register_device отказывает (42501) только токену удалённой сессии
      // (отзыв устройства, I4) или пользователю без app_user: в обоих
      // случаях нужен новый вход с учётными данными.
      if (e.code == '42501') throw FreshSignInRequired(userId);
      rethrow;
    }
  }

  static const _refusals = {
    'core_version_too_old',
    'not_authorized',
    'scope_not_assigned',
    'tournament_ended',
    'not_enabled_in_v1',
  };

  @override
  Future<Lease> startWork(
    String userId,
    String tournamentId,
    String deviceId,
    Map<String, Object?> scope,
    String coreVersion,
  ) async {
    final c = await _client(userId);
    final Map<String, Object?> r;
    try {
      r = (await guard(
        userId,
        () => c.rpc<Map<String, dynamic>>(
          'start_work',
          params: {
            'p_tournament': tournamentId,
            'p_device': deviceId,
            'p_scope': scope,
            'p_core_version': coreVersion,
          },
        ),
      )).cast<String, Object?>();
    } on PostgrestException catch (e) {
      if (_refusals.contains(e.message)) throw StartWorkRefused(e.message);
      rethrow;
    }
    final me = await guard(
      userId,
      () => c.from('app_user').select('person_id').eq('id', userId).single(),
    );
    return Lease(
      id: r['lease_id']! as String,
      tournamentId: tournamentId,
      deviceId: deviceId,
      personId: me['person_id']! as String,
      scope: ((r['scope'] ?? const <String, Object?>{}) as Map)
          .cast<String, Object?>(),
      expiresAt: DateTime.parse(r['expires_at']! as String).toUtc(),
    );
  }

  /// Все строки выборки страницами по 1000 (предел PostgREST).
  Future<List<Map<String, dynamic>>> _all(
    String userId,
    PostgrestTransformBuilder<List<Map<String, dynamic>>> Function(int from)
    query,
  ) async {
    const page = 1000;
    final out = <Map<String, dynamic>>[];
    for (var from = 0; ; from += page) {
      final rows = await guard(userId, () => query(from));
      out.addAll(rows);
      if (rows.length < page) return out;
    }
  }

  @override
  Future<Map<String, Object?>> loadScope(
    String userId,
    String tournamentId,
  ) async {
    final c = await _client(userId);
    PostgrestFilterBuilder<List<Map<String, dynamic>>> of(
      String table,
      String columns,
    ) => c.from(table).select(columns).eq('tournament_id', tournamentId);

    final stages = await _all(
      userId,
      (f) => of(
        'stage',
        'id, kind, competition_id, params, lifecycle',
      ).order('id').range(f, f + 999),
    );
    final competitions = await _all(
      userId,
      (f) => of(
        'competition',
        'id, tournament_discipline_id',
      ).order('id').range(f, f + 999),
    );
    final disciplines = await _all(
      userId,
      (f) => of(
        'tournament_discipline',
        'id, params',
      ).order('id').range(f, f + 999),
    );
    final field = await _all(
      userId,
      (f) => of(
        'stage_field',
        'stage_id, entry_id',
      ).order('stage_id').order('entry_id').range(f, f + 999),
    );
    final matches = await _all(
      userId,
      (f) => of(
        'match',
        'id, stage_id, kind, round, position',
      ).order('id').range(f, f + 999),
    );
    final tournament = await guard(
      userId,
      () => c
          .from('tournament')
          .select('org_id, settings')
          .eq('id', tournamentId)
          .single(),
    );
    final org = await guard(
      userId,
      () => c
          .from('organization')
          .select('export_public_key')
          .eq('id', tournament['org_id'] as String)
          .maybeSingle(),
    );

    final tdOfCompetition = {
      for (final r in competitions)
        r['id'] as String: r['tournament_discipline_id'] as String,
    };
    final paramsOfTd = {
      for (final r in disciplines) r['id'] as String: r['params'],
    };
    final settings = (tournament['settings'] as Map?) ?? const {};
    return {
      'stages': [
        for (final s in stages)
          {
            'stage_id': s['id'],
            'kind': s['kind'],
            'discipline_params':
                paramsOfTd[tdOfCompetition[s['competition_id']]] ??
                const <String, Object?>{},
            'stage_params': s['params'] ?? const <String, Object?>{},
            'field_entry_ids': [
              for (final f in field)
                if (f['stage_id'] == s['id']) f['entry_id'],
            ],
            'matches': [
              for (final m in matches)
                if (m['stage_id'] == s['id'])
                  {
                    'match_id': m['id'],
                    'kind': m['kind'],
                    'round': m['round'],
                    'position': m['position'],
                  },
            ],
            'lifecycle': s['lifecycle'],
          },
      ],
      'export_public_key': org?['export_public_key'],
      if (_graceSeconds(settings['device_revoke_grace']) case final g?)
        'device_revoke_grace_s': g,
    };
  }

  /// `device_revoke_grace` в настройках турнира: секунды числом или
  /// интервал вида «72 hours».
  static int? _graceSeconds(Object? v) {
    if (v is num) return v.toInt();
    if (v is! String) return null;
    final m = RegExp(
      r'^\s*(\d+)\s*(second|minute|hour|day)s?\s*$',
    ).firstMatch(v);
    if (m == null) return null;
    final n = int.parse(m[1]!);
    return switch (m[2]) {
      'second' => n,
      'minute' => n * 60,
      'hour' => n * 3600,
      _ => n * 86400,
    };
  }

  @override
  Future<AccessSnapshot> readAccess(
    String userId,
    String tournamentId,
    String deviceId,
  ) async {
    final c = await _client(userId);
    final me = await guard(
      userId,
      () => c.from('app_user').select('person_id').eq('id', userId).single(),
    );
    final person = me['person_id'] as String;
    final now = DateTime.now().toUtc().toIso8601String();
    final assignments = await guard(
      userId,
      () => c
          .from('staff_assignment')
          .select('scope, valid_to, role(key)')
          .eq('tournament_id', tournamentId)
          .eq('person_id', person)
          .lte('valid_from', now)
          .order('id'),
    );
    final device = await guard(
      userId,
      () => c
          .from('device')
          .select('revoked_at, revoked_by')
          .eq('id', deviceId)
          .maybeSingle(),
    );
    final lease = await guard(
      userId,
      () => c
          .from('scoring_lease')
          .select('id, scope, expires_at, revoked_at, revoked_by')
          .eq('tournament_id', tournamentId)
          .eq('device_id', deviceId)
          .order('issued_at', ascending: false)
          .limit(1)
          .maybeSingle(),
    );
    // Под чужой сессией устройство автора не видно (RLS) и читалось бы как
    // отозванное — стирание данных автора из-за смены пользователя.
    _ensureStill(c, userId, 'reading access');
    return AccessSnapshot(
      // Устройство не видно — значит, не наше или удалено: как отозванное.
      deviceRevoked: device == null || device['revoked_at'] != null,
      assignments: [
        for (final a in assignments)
          if (a['valid_to'] == null ||
              DateTime.parse(a['valid_to'] as String).isAfter(DateTime.now()))
            {
              'role': (a['role'] as Map?)?['key'],
              'scope': a['scope'] ?? const <String, Object?>{},
            },
      ],
      lease: lease == null
          ? null
          : Lease(
              id: lease['id'] as String,
              tournamentId: tournamentId,
              deviceId: deviceId,
              personId: person,
              scope: ((lease['scope'] ?? const <String, Object?>{}) as Map)
                  .cast<String, Object?>(),
              expiresAt: DateTime.parse(lease['expires_at'] as String).toUtc(),
              revoked: lease['revoked_at'] != null,
            ),
      revokedBy: (lease?['revoked_by'] ?? device?['revoked_by']) as String?,
    );
  }

  @override
  Future<List<ServerUnitScore>> unitScores(
    String userId,
    String tournamentId,
    List<String> unitIds,
  ) async {
    if (unitIds.isEmpty) return const [];
    final c = await _client(userId);
    final rows = await _all(
      userId,
      (f) => c
          .from('proj_unit_score')
          .select('unit_id, side, arrows, total, flags, computed_at_seq')
          .eq('tournament_id', tournamentId)
          .inFilter('unit_id', unitIds)
          .order('unit_id')
          .order('side')
          .range(f, f + 999),
    );
    return [
      for (final r in rows) ServerUnitScore.fromRow(r.cast<String, Object?>()),
    ];
  }

  @override
  Stream<StaffSignal> staffSignals(String tournamentId) {
    late final _Signals sub;
    final out = StreamController<StaffSignal>.broadcast(
      onListen: () {
        _subscriptions.add(sub);
        final user = _signalUser;
        final c = user == null ? null : _clients[user];
        if (c != null) unawaited(sub.reopen(c));
      },
      onCancel: () async {
        _subscriptions.remove(sub);
        await sub.close();
      },
    );
    sub = _Signals(tournamentId, out);
    return out.stream;
  }
}

/// Ключи подписи устройств через RPC `device_signing_key` — для проверки
/// файла выгрузки ([openExport]) под сессией главного судьи (право
/// `quarantine.resolve` в турнире).
final class SupabaseDeviceKeys implements DeviceKeys {
  SupabaseDeviceKeys(this._client);
  final SupabaseClient _client;

  @override
  Future<DeviceSigningKey?> signingKey(
    String tournamentId,
    String deviceId,
  ) async {
    final rows = await _client.rpc<List<dynamic>>(
      'device_signing_key',
      params: {'p_tournament': tournamentId, 'p_device': deviceId},
    );
    if (rows.isEmpty) return null;
    final r = (rows.single as Map).cast<String, Object?>();
    return DeviceSigningKey(
      userId: r['user_id']! as String,
      publicKey: r['signing_public_key'] as String?,
      revoked: r['revoked'] == true,
    );
  }
}

/// Одна подписка на `t:{tid}:staff`: канал открыт от имени текущего клиента.
final class _Signals {
  _Signals(this.tournamentId, this.out);

  final String tournamentId;
  final StreamController<StaffSignal> out;
  RealtimeChannel? _channel;

  Future<void> reopen(SupabaseClient c) async {
    await close();
    var ch = c.channel(
      't:$tournamentId:staff',
      opts: const RealtimeChannelConfig(private: true),
    );
    for (final kind in ['event', 'lease', 'assignment', 'projection']) {
      ch = ch.onBroadcast(
        event: kind,
        callback: (p) {
          final payload = ((p['payload'] ?? p) as Map).cast<String, Object?>();
          if (!out.isClosed) {
            out.add(StaffSignal(payload['kind'] as String? ?? kind, payload));
          }
        },
      );
    }
    _channel = ch..subscribe();
  }

  Future<void> close() async {
    final ch = _channel;
    _channel = null;
    if (ch != null) await ch.unsubscribe();
  }
}
