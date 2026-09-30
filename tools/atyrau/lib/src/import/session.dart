/// The database side of `atyrau import`: deterministic ids and the session
/// that writes as the `nysana_import` role.
///
/// Every write of the import runs under `SET ROLE nysana_import` (core spec
/// §2.2, subproject 2 §4.4): configuration through the role's column grants
/// and RLS, people through `import_person_claim`, results only through
/// `submit_events` (the same ingest trigger as live events). The connecting
/// login only needs to be a member of `nysana_import` (locally `postgres`);
/// nothing is written with its own rights.
library;

import 'dart:convert';

import 'package:postgres/postgres.dart';
import 'package:uuid/uuid.dart';

/// UUID v5 namespace of the ALTYN ORDA Atyrau import
/// (`uuid5(NAMESPACE_URL, "https://nysana.live/import/altyn-orda-atyrau")`).
const importNamespace = '0cc32519-926f-558e-999a-1fc6de602feb';

/// Default slug of the imported tournament; every tournament-level id is
/// derived from it, so the same export under the same slug gives the same
/// ids (a repeat import is a repeat, not a second tournament).
const defaultTournamentSlug = 'altyn-orda-atyrau-2026';

/// Deterministic ids from source keys (UUID v5).
class ImportIds {
  ImportIds(this.slug);

  final String slug;

  static const _uuid = Uuid();

  /// An id scoped to the tournament: `v5(namespace, "<slug>/<key>")`.
  String of(String key) => _uuid.v5(importNamespace, '$slug/$key');

  /// Ids shared by every import of the organiser (not tournament-scoped).
  static String global(String key) => _uuid.v5(importNamespace, key);

  String get tournament => of('tournament');
  static String get organization => global('organization/altyn-orda');
}

/// The response of the ingest trigger to one event.
class SubmitResult {
  const SubmitResult(
    this.eventId,
    this.status,
    this.reason, {
    this.originalStatus,
    this.originalReason,
    this.quarantineOutcome,
  });

  final String eventId;

  /// `accepted`, `duplicate`, `quarantined`, `rejected`, `retry` or
  /// `duplicate_mismatch`.
  final String status;
  final String? reason;

  /// For a `duplicate`: the journal's status of the earlier event
  /// (`accepted`, `quarantined` or `rejected`), its reason, and the outcome
  /// of its quarantine (`accept` / `reject`) if one was decided.
  final String? originalStatus;
  final String? originalReason;
  final String? quarantineOutcome;

  /// The event is in the journal as admitted: accepted now, or a duplicate
  /// of an earlier event that was accepted (or admitted from quarantine). A
  /// duplicate of a rejected (or still quarantined) event is not.
  bool get ok =>
      status == 'accepted' ||
      (status == 'duplicate' &&
          (originalStatus == 'accepted' ||
              (originalStatus == 'quarantined' &&
                  quarantineOutcome == 'accept')));

  /// The reason for the report: for a duplicate that is not [ok], the
  /// original status and reason.
  String? get detail => status == 'duplicate' && !ok
      ? [
          'original ${originalStatus ?? 'unknown'}',
          ?originalReason,
          if (quarantineOutcome != null) 'quarantine $quarantineOutcome',
        ].join(' ')
      : reason;
}

/// Opens a connection for [dbUrl] (`postgres://user:pass@host:port/db`).
Future<Connection> openDb(String dbUrl) {
  final uri = Uri.parse(dbUrl);
  final userInfo = uri.userInfo.split(':');
  return Connection.open(
    Endpoint(
      host: uri.host,
      port: uri.hasPort ? uri.port : 5432,
      database: uri.pathSegments.isEmpty ? 'postgres' : uri.pathSegments.first,
      username: userInfo.isEmpty || userInfo.first.isEmpty
          ? null
          : Uri.decodeComponent(userInfo.first),
      password: userInfo.length > 1 ? Uri.decodeComponent(userInfo[1]) : null,
    ),
    settings: ConnectionSettings(
      sslMode: uri.queryParameters['sslmode'] == 'require'
          ? SslMode.require
          : SslMode.disable,
    ),
  );
}

/// A failure of the import that stops it (not an event status: those go to
/// the report).
class ImportException implements Exception {
  const ImportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// A connection acting as `nysana_import` on behalf of the operator's
/// `app_user` ([operatorUserId]): `auth.uid()` is the operator (the author of
/// every imported event and of the registry claims), the Postgres role is
/// `nysana_import`.
class ImportSession {
  ImportSession._(this.connection, this.operatorUserId);

  final Connection connection;
  final String operatorUserId;

  /// Opens the session. The operator must have an `app_user` linked to a
  /// `person` (the ingest trigger rejects authors without one: `no_person`).
  static Future<ImportSession> open(
    String dbUrl, {
    required String operatorUserId,
  }) async {
    final c = await openDb(dbUrl);
    try {
      final person = await c.execute(
        Sql.named(
          'select person_id::text from public.app_user where id = @u::uuid',
        ),
        parameters: {'u': operatorUserId},
      );
      if (person.isEmpty || person.first.first == null) {
        throw ImportException(
          'operator $operatorUserId has no app_user linked to a person; the '
          'ingest trigger would reject every event (no_person)',
        );
      }
      await c.execute(
        Sql.named("select set_config('request.jwt.claims', @c, false)"),
        parameters: {
          'c': jsonEncode({'sub': operatorUserId, 'role': 'authenticated'}),
        },
      );
      await c.execute('set role nysana_import');
    } on Object {
      await c.close();
      rethrow;
    }
    return ImportSession._(c, operatorUserId);
  }

  Future<void> close() => connection.close();

  Future<Result> query(String sql, [Map<String, Object?> params = const {}]) =>
      connection.execute(Sql.named(sql), parameters: params);

  /// `submit_events` in batches of at most 100 (the RPC's limit); one result
  /// per event, in order. A transient `retry` (lock timeout, concurrent
  /// duplicate) is sent again after `retry_after_ms`, up to [maxRetries]
  /// times; a `retry` left after that is returned as it is (and reported).
  Future<List<SubmitResult>> submit(
    List<Map<String, Object?>> events, {
    int maxRetries = 5,
  }) async {
    final out = <SubmitResult>[];
    for (var i = 0; i < events.length; i += 100) {
      final batch = events.sublist(
        i,
        i + 100 > events.length ? events.length : i + 100,
      );
      final results = await _submitBatch(batch);
      for (var attempt = 0; attempt < maxRetries; attempt++) {
        final again = [
          for (var k = 0; k < batch.length; k++)
            if (results[k].status == 'retry') k,
        ];
        if (again.isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final retried = await _submitBatch([for (final k in again) batch[k]]);
        for (var j = 0; j < again.length; j++) {
          results[again[j]] = retried[j];
        }
      }
      out.addAll(results);
    }
    return out;
  }

  Future<List<SubmitResult>> _submitBatch(
    List<Map<String, Object?>> batch,
  ) async {
    final r = await connection.execute(
      Sql.named('select public.submit_events(@b::jsonb)::text'),
      parameters: {'b': jsonEncode(batch)},
    );
    return [
      for (final raw in jsonDecode(r.first.first! as String) as List<Object?>)
        if (raw case final Map<String, Object?> m)
          SubmitResult(
            m['event_id']! as String,
            m['status']! as String,
            m['reason'] as String?,
            originalStatus: m['original_status'] as String?,
            originalReason: m['original_reason'] as String?,
            quarantineOutcome: m['quarantine_outcome'] as String?,
          ),
    ];
  }
}
