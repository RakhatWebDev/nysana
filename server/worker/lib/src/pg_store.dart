import 'package:postgres/postgres.dart';

import 'model.dart';
import 'store.dart';

const _eventColumns = '''
  l.seq, l.tx_id::text as tx_id, l.event_id, l.tournament_id, l.stage_id,
  l.unit_id, l.type, l.level, l.payload, l.supersedes_event_id,
  l.authority_ref, l.author_person_id, l.on_behalf_of_person_id,
  l.source::text as source, l.unit_event_no, l.stage_event_no,
  l.stage_event_no_seen, l.effective_at, l.ingest_status::text as ingest_status,
  nysana_private.admitted(l) as admitted
''';

/// [WorkerStore] на Postgres (§2): воркер работает только как роль
/// `nysana_worker` (§5.1) — [connect] открывает `NYSANA_DB_URL` и сразу
/// переключает сессию через `set role nysana_worker`. В этой задаче —
/// только чтение (§5.2 горизонт/курсор, §6 снимок этапа); запись
/// (`writeStage`, `advanceCursor`) и очередь турниров (`tournamentsWithWork`)
/// — задачи `fold`/`projection`/`loop`.
final class PgStore implements WorkerStore {
  PgStore(this._connection);

  final Connection _connection;

  /// Открывает [dbUrl] (`postgres://user[:password]@host[:port]/db`) как
  /// `Connection.open`, затем `set role nysana_worker`.
  static Future<PgStore> connect(String dbUrl) async {
    final uri = Uri.parse(dbUrl);
    final userInfo = uri.userInfo.split(':');
    final connection = await Connection.open(
      Endpoint(
        host: uri.host,
        port: uri.hasPort ? uri.port : 5432,
        database: uri.pathSegments.isEmpty
            ? 'postgres'
            : uri.pathSegments.first,
        username: userInfo.isEmpty || userInfo.first.isEmpty
            ? null
            : userInfo.first,
        password: userInfo.length > 1 ? userInfo[1] : null,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable),
    );
    await connection.execute('set role nysana_worker');
    return PgStore(connection);
  }

  @override
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  }) async {
    final result = await _connection.execute(
      Sql.named('''
select $_eventColumns
from public.event_log l
where l.tournament_id = @t::uuid
  and (l.tx_id, l.seq) > (@tx::xid8, @seq)
  and l.tx_id < pg_snapshot_xmin(pg_current_snapshot())
  and l.ingest_status <> 'rejected'
order by l.tx_id, l.seq
limit @limit
'''),
      parameters: {
        't': tournamentId,
        'tx': after?.txId ?? '0',
        'seq': after?.seq ?? 0,
        'limit': limit,
      },
    );
    final events = [
      for (final row in result) _toStoredEvent(row.toColumnMap()),
    ];
    return (events, events.isEmpty ? null : events.last.cursor);
  }

  @override
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId) async {
    final result = await _connection.execute(
      Sql.named('''
select $_eventColumns
from public.event_log l
where l.stage_id = @s::uuid and nysana_private.admitted(l)
order by l.tx_id, l.seq
'''),
      parameters: {'s': stageId},
    );
    return [for (final row in result) _toStoredEvent(row.toColumnMap())];
  }

  @override
  Future<StageInputs?> stageInputs(String stageId) async {
    final stageRows = await _connection.execute(
      Sql.named('''
select s.id, s.tournament_id, s.competition_id, s.kind::text as kind, s.seq,
       s.params, td.params as discipline_params
from public.stage s
join public.competition c on c.id = s.competition_id
join public.tournament_discipline td on td.id = c.tournament_discipline_id
where s.id = @s::uuid and s.started_at is not null
'''),
      parameters: {'s': stageId},
    );
    if (stageRows.isEmpty) return null;
    final stage = stageRows.first.toColumnMap();

    final fieldRows = await _connection.execute(
      Sql.named(
        'select entry_id::text as entry_id from public.stage_field '
        'where stage_id = @s::uuid',
      ),
      parameters: {'s': stageId},
    );
    final matchRows = await _connection.execute(
      Sql.named('''
select id, kind, round, "position" from public.match
where stage_id = @s::uuid
order by round, "position"
'''),
      parameters: {'s': stageId},
    );
    final events = await admittedEventsOfStage(stageId);

    return StageInputs(
      stageId: stage['id'] as String,
      tournamentId: stage['tournament_id'] as String,
      competitionId: stage['competition_id'] as String,
      stageKind: stage['kind'] as String,
      stageSeq: stage['seq'] as int,
      stageParams: _asMap(stage['params']),
      disciplineParams: _asMap(stage['discipline_params']),
      fieldEntryIds: [
        for (final row in fieldRows) row.toColumnMap()['entry_id'] as String,
      ],
      matches: [for (final row in matchRows) _toStageMatch(row.toColumnMap())],
      events: events,
    );
  }

  @override
  Future<List<String>> tournamentsWithWork() {
    throw UnimplementedError('written by the loop module (a later task)');
  }

  @override
  Future<ProjectionSet> currentProjections(String stageId) {
    throw UnimplementedError('written by the projection module (a later task)');
  }

  @override
  Future<void> writeStage(int epoch, StageWrite w) {
    throw UnimplementedError('written by the projection module (a later task)');
  }

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) {
    throw UnimplementedError('written by the loop module (a later task)');
  }

  StoredEvent _toStoredEvent(Map<String, dynamic> row) => StoredEvent(
    seq: row['seq'] as int,
    txId: row['tx_id'] as String,
    eventId: row['event_id'] as String,
    tournamentId: row['tournament_id'] as String,
    stageId: row['stage_id'] as String?,
    unitId: row['unit_id'] as String?,
    type: row['type'] as String,
    level: row['level'] as String,
    payload: _asMap(row['payload']),
    supersedesEventId: row['supersedes_event_id'] as String?,
    authorityRef: row['authority_ref'] as String?,
    authorPersonId: row['author_person_id'] as String,
    onBehalfOfPersonId: row['on_behalf_of_person_id'] as String?,
    source: row['source'] as String,
    unitEventNo: row['unit_event_no'] as int?,
    stageEventNo: row['stage_event_no'] as int?,
    stageEventNoSeen: row['stage_event_no_seen'] as int?,
    effectiveAt: (row['effective_at'] as DateTime).toUtc(),
    ingestStatus: row['ingest_status'] as String,
    admitted: row['admitted'] as bool,
  );

  StageMatch _toStageMatch(Map<String, dynamic> row) => StageMatch(
    matchId: row['id'] as String,
    kind: row['kind'] as String,
    round: row['round'] as int,
    position: row['position'] as int,
  );

  Map<String, Object?> _asMap(Object? v) =>
      v == null ? const {} : Map<String, Object?>.from(v as Map);
}
