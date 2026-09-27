import 'dart:convert';

import 'package:nysana_core/nysana_core.dart' show normalizeJson;
import 'package:postgres/postgres.dart';

import 'broadcast.dart';
import 'lease.dart';
import 'model.dart';
import 'projection.dart';
import 'store.dart';

const _eventColumns = '''
  l.seq, l.tx_id::text as tx_id, l.event_id, l.tournament_id, l.stage_id,
  l.unit_id, l.type, l.level, l.payload, l.supersedes_event_id,
  l.authority_ref, l.author_person_id, l.on_behalf_of_person_id,
  l.source::text as source, l.unit_event_no, l.stage_event_no,
  l.stage_event_no_seen, l.effective_at, l.ingest_status::text as ingest_status,
  nysana_private.admitted(l) as admitted
''';

/// Открывает [dbUrl] (`postgres://user[:password]@host[:port]/db`) как
/// `Connection.open`, затем `set role nysana_worker` (§5.1) — и для
/// хранилища, и для отдельной сессии аренды (`Lease`). `?sslmode=require`/
/// `verify-full` в [dbUrl] включает TLS; по умолчанию — без TLS (локальный
/// стек).
Future<Connection> openWorkerConnection(String dbUrl) async {
  final uri = Uri.parse(dbUrl);
  final userInfo = uri.userInfo.split(':');
  final connection = await Connection.open(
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
      sslMode: switch (uri.queryParameters['sslmode']) {
        'require' => SslMode.require,
        'verify-full' => SslMode.verifyFull,
        _ => SslMode.disable,
      },
    ),
  );
  await connection.execute('set role nysana_worker');
  return connection;
}

/// [WorkerStore] на Postgres (§2): воркер работает только как роль
/// `nysana_worker` (§5.1) — [connect] открывает `NYSANA_DB_URL` и сразу
/// переключает сессию через `set role nysana_worker`. Чтение — §5.2
/// горизонт/курсор, §6 снимок этапа (задача 5); [currentProjections]/
/// [writeStage] — запись проекций и каналов (§7, §8, задача 9). Очередь
/// турниров (`tournamentsWithWork`) и продвижение курсора (`advanceCursor`)
/// — задача `loop`.
final class PgStore implements WorkerStore {
  PgStore(this._connection);

  final Connection _connection;

  /// Открывает [dbUrl] ([openWorkerConnection]) как хранилище воркера.
  static Future<PgStore> connect(String dbUrl) async =>
      PgStore(await openWorkerConnection(dbUrl));

  /// Соединение хранилища открыто — `false` после разрыва, `main` тогда
  /// выходит с кодом 1 (перезапуск делает контейнер).
  bool get isOpen => _connection.isOpen;

  Future<void> close() => _connection.close();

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
  and l.tx_id < pg_snapshot_xmin(pg_current_snapshot())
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
  Future<List<String>> tournamentsWithWork() async {
    // По турниру — один индексный probe (`event_log_tournament_order`), а не
    // скан всего журнала на каждый опрос.
    final result = await _connection.execute('''
select t.id::text as tournament_id
from public.tournament t
left join public.worker_cursor wc on wc.tournament_id = t.id
where exists (
  select 1 from public.event_log l
  where l.tournament_id = t.id
    and (l.tx_id, l.seq) > (coalesce(wc.cursor_tx, '0'::xid8), coalesce(wc.cursor_seq, 0))
    and l.tx_id < pg_snapshot_xmin(pg_current_snapshot())
    and l.ingest_status <> 'rejected'
)
''');
    return [
      for (final row in result) row.toColumnMap()['tournament_id'] as String,
    ];
  }

  @override
  Future<Cursor?> currentCursor(String tournamentId) async {
    final result = await _connection.execute(
      Sql.named('''
select cursor_tx::text as cursor_tx, cursor_seq
from public.worker_cursor
where tournament_id = @t::uuid
'''),
      parameters: {'t': tournamentId},
    );
    if (result.isEmpty) return null;
    final row = result.first.toColumnMap();
    return Cursor(row['cursor_tx'] as String, row['cursor_seq'] as int);
  }

  @override
  Future<ProjectionSet> currentProjections(String stageId) async {
    final stageRows = await _connection.execute(
      Sql.named('select competition_id from public.stage where id = @s::uuid'),
      parameters: {'s': stageId},
    );
    // Этап не существует — как будто ни одна таблица ещё не заведена.
    if (stageRows.isEmpty) return const ProjectionSet();
    final competitionId = stageRows.first.toColumnMap()['competition_id']!;

    final status = await _connection.execute(
      Sql.named('''
select stage_id, flags, error, computed_at_seq, computed_at_stage_event_no,
       core_version
from public.proj_stage_status
where stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    final unitScore = await _connection.execute(
      Sql.named('''
select pus.unit_id, pus.side, pus.arrows, pus.total, pus.flags,
       pus.computed_at_seq, pus.core_version
from public.proj_unit_score pus
join public.result_unit ru on ru.id = pus.unit_id
where ru.stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    final standing = await _connection.execute(
      Sql.named('''
select stage_id, entry_id, rank, total, tiebreak, tie_group, qualified,
       seed, computed_at_seq, core_version
from public.proj_standing
where stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    final match = await _connection.execute(
      Sql.named('''
select pm.match_id, pm.entry1, pm.entry2, pm.state, pm.status,
       pm.winner_entry, pm.live, pm.computed_at_seq, pm.core_version
from public.proj_match pm
join public.match m on m.id = pm.match_id
where m.stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    final bracketSlot = await _connection.execute(
      Sql.named('''
select stage_id, kind, round, "position", entry_id, source, conflict,
       computed_at_seq, core_version
from public.proj_bracket_slot
where stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    // proj_final_ranking несёт competition_id, не stage_id (§7 — своего
    // этапа у неё нет, ключ (competition_id, entry_id)), поэтому «текущее
    // состояние» здесь — все строки конкурса, а не одного этапа. Это
    // безопасно только пока ровно один этап конкурса вообще её ведёт —
    // сетка, а если сетки в дисциплине нет вовсе, тогда сама квалификация
    // (fold.dart: `_foldQualification` эту таблицу никогда не трогает —
    // сегодня её пишет только `_foldElimination`, см. fold_test.dart
    // «единственный источник proj_final_ranking»).
    //
    // Если бы и квалификация, и сетка одного конкурса когда-нибудь обе
    // стали её вести, их diffStage дрались бы за одни и те же строки:
    // currentProjections для этапа A увидела бы строки, которые независимо
    // от него пишет/удаляет этап B, и решение об upsert/delete было бы
    // основано на устаревшем «текущем» срезе — в этом случае вести таблицу
    // должен только последний этап конкурса, а не оба сразу.
    final finalRanking = await _connection.execute(
      Sql.named('''
select competition_id, entry_id, place, computed_at_seq, core_version
from public.proj_final_ranking
where competition_id = @c::uuid
'''),
      parameters: {'c': competitionId},
    );
    final teamStanding = await _connection.execute(
      Sql.named('''
select stage_id, group_key, rank, points, breakdown, computed_at_seq,
       core_version
from public.proj_team_standing
where stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );
    // proj_protest несёт protest_event_id, не stage_id (§7 — своего этапа у
    // неё, как и у proj_final_ranking выше, нет): «текущее» для этого этапа —
    // join через protest_case.stage_id, единственная связь между ними.
    final protest = await _connection.execute(
      Sql.named('''
select pp.protest_event_id, pp.unit_id, pp.status, pp.deadline, pp.signatures,
       pp.appeal_status, pp.computed_at_seq, pp.core_version
from public.proj_protest pp
join public.protest_case pc on pc.filed_event_id = pp.protest_event_id
where pc.stage_id = @s::uuid
'''),
      parameters: {'s': stageId},
    );

    return ProjectionSet(
      tables: {
        'proj_stage_status': [for (final r in status) r.toColumnMap()],
        'proj_unit_score': [for (final r in unitScore) r.toColumnMap()],
        'proj_standing': [for (final r in standing) r.toColumnMap()],
        'proj_match': [for (final r in match) r.toColumnMap()],
        'proj_bracket_slot': [for (final r in bracketSlot) r.toColumnMap()],
        'proj_final_ranking': [for (final r in finalRanking) r.toColumnMap()],
        'proj_team_standing': [for (final r in teamStanding) r.toColumnMap()],
        'proj_protest': [for (final r in protest) _protestRowFromDb(r)],
      },
    );
  }

  @override
  Future<void> writeStage(
    int epoch,
    StageWrite w, {
    Future<void> Function()? beforeCommit,
  }) async {
    await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      // `unique (stage_id, seed) deferrable`: строки пишутся по одной, и при
      // обмене посевами промежуточное состояние занимает один seed дважды.
      await tx.execute('set constraints all deferred');

      await _deleteRows(
        tx,
        'proj_unit_score',
        projectionPrimaryKeys['proj_unit_score']!,
        w.deletes['proj_unit_score'],
      );
      await _deleteRows(
        tx,
        'proj_standing',
        projectionPrimaryKeys['proj_standing']!,
        w.deletes['proj_standing'],
      );
      await _deleteRows(
        tx,
        'proj_match',
        projectionPrimaryKeys['proj_match']!,
        w.deletes['proj_match'],
      );
      await _deleteRows(
        tx,
        'proj_bracket_slot',
        projectionPrimaryKeys['proj_bracket_slot']!,
        w.deletes['proj_bracket_slot'],
      );
      await _deleteRows(
        tx,
        'proj_final_ranking',
        projectionPrimaryKeys['proj_final_ranking']!,
        w.deletes['proj_final_ranking'],
      );
      await _deleteRows(
        tx,
        'proj_team_standing',
        projectionPrimaryKeys['proj_team_standing']!,
        w.deletes['proj_team_standing'],
      );
      await _deleteRows(
        tx,
        'proj_protest',
        projectionPrimaryKeys['proj_protest']!,
        w.deletes['proj_protest'],
      );

      await _upsertRows(
        tx,
        'proj_unit_score',
        projectionPrimaryKeys['proj_unit_score']!,
        w.upserts['proj_unit_score'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_standing',
        projectionPrimaryKeys['proj_standing']!,
        w.upserts['proj_standing'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_match',
        projectionPrimaryKeys['proj_match']!,
        w.upserts['proj_match'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_bracket_slot',
        projectionPrimaryKeys['proj_bracket_slot']!,
        w.upserts['proj_bracket_slot'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_final_ranking',
        projectionPrimaryKeys['proj_final_ranking']!,
        w.upserts['proj_final_ranking'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_team_standing',
        projectionPrimaryKeys['proj_team_standing']!,
        w.upserts['proj_team_standing'],
        w.tournamentId,
      );
      await _upsertRows(
        tx,
        'proj_protest',
        projectionPrimaryKeys['proj_protest']!,
        w.upserts['proj_protest'],
        w.tournamentId,
      );

      await _upsertStageStatus(tx, w);

      // Служебный канал уходит всегда — proj_stage_status пишется на каждый
      // проход (курсор/флаги/ошибка нужны штабу и тогда, когда данные не
      // изменились). Публичный — только турнирам public (§8; решение
      // принимается здесь, а не в `broadcast`, потому что только здесь есть
      // доступ к `tournament.visibility` в этой же транзакции, §4) и только
      // когда рефолд реально что-то поменял хоть в одной публичной таблице:
      // после fix round 1 диф игнорирует метаданные (`computed_at_seq`/
      // `core_version`), так что чистый рефолд без изменений в данных даёт
      // пустые upserts/deletes — слать публичному зрителю «tables: []» ему
      // не сообщило бы ничего нового, только лишний трафик на каждый тик.
      await _send(tx, staffProjectionMessage(w));
      final tables = {...w.upserts.keys, ...w.deletes.keys};
      if (tables.isNotEmpty && await _isPublicTournament(tx, w.tournamentId)) {
        await _send(tx, publicProjectionMessage(w, tables));
      }

      // Тестовый крючок (нет в задании): единственный способ удержать
      // транзакцию `writeStage` открытой снаружи, чтобы проверить «сообщение
      // видно только после коммита» второй сессией — `runTx` не даёт другого
      // способа приостановить свою же транзакцию между шагом записи и
      // коммитом. `null` в бою — не меняет поведение.
      if (beforeCommit != null) await beforeCommit();
    });
  }

  @override
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  ) async {
    await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      await tx.execute(
        Sql.named('''
insert into public.worker_cursor (tournament_id, cursor_tx, cursor_seq, core_version)
values (@t::uuid, @tx::xid8, @seq, @cv)
on conflict (tournament_id) do update set
  cursor_tx = excluded.cursor_tx,
  cursor_seq = excluded.cursor_seq,
  core_version = excluded.core_version
'''),
        parameters: {
          't': tournamentId,
          'tx': c.txId,
          'seq': c.seq,
          'cv': coreVersion,
        },
      );
    });
  }

  @override
  Future<List<StageMeta>> stagesOfTournament(String tournamentId) async {
    final result = await _connection.execute(
      Sql.named('''
select s.id, s.competition_id, c.tournament_discipline_id, s.seq,
       s.kind::text as kind
from public.stage s
join public.competition c on c.id = s.competition_id
where s.tournament_id = @t::uuid
'''),
      parameters: {'t': tournamentId},
    );
    return [
      for (final row in result)
        StageMeta(
          stageId: row.toColumnMap()['id'] as String,
          competitionId: row.toColumnMap()['competition_id'] as String,
          tournamentDisciplineId:
              row.toColumnMap()['tournament_discipline_id'] as String,
          seq: row.toColumnMap()['seq'] as int,
          kind: row.toColumnMap()['kind'] as String,
        ),
    ];
  }

  @override
  Future<List<String>> releasedStagesOf(String resolutionEventId) async {
    final result = await _connection.execute(
      Sql.named('''
select distinct l.stage_id::text as stage_id
from public.quarantine_outcome qo
join public.event_log l on l.event_id = qo.event_id
where qo.resolution_event_id = @r::uuid
  and qo.outcome = 'accept'
  and l.stage_id is not null
'''),
      parameters: {'r': resolutionEventId},
    );
    return [for (final row in result) row.toColumnMap()['stage_id'] as String];
  }

  @override
  Future<Map<String, String>> entryGroups(
    String tournamentId,
    String groupBy,
  ) async {
    final result = await _connection.execute(
      Sql.named('''
select e.id::text as entry_id, e.delegation_id::text as delegation_id,
       d.country as country
from public.entry e
join public.delegation d on d.id = e.delegation_id
where e.tournament_id = @t::uuid
'''),
      parameters: {'t': tournamentId},
    );
    return {
      for (final row in result)
        row.toColumnMap()['entry_id'] as String:
            (groupBy == 'country'
                    ? row.toColumnMap()['country']
                    : row.toColumnMap()['delegation_id'])
                as String,
    };
  }

  @override
  Future<RecomputeJob?> claimRecomputeJob(int epoch) async {
    final result = await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      return tx.execute('''
update public.recompute_job
set status = 'running'
where id = (
  select id from public.recompute_job
  where status = 'queued'
  order by priority desc, created_at
  for update skip locked
  limit 1
)
returning id::text, scope, reason, priority
''');
    });
    if (result.isEmpty) return null;
    final row = result.first.toColumnMap();
    return RecomputeJob(
      id: row['id'] as String,
      scope: _asMap(row['scope']),
      reason: row['reason'] as String,
      priority: row['priority'] as int,
    );
  }

  @override
  Future<void> requeueRecomputeJob(String jobId) async {
    await _connection.execute(
      Sql.named(
        "update public.recompute_job set status = 'queued' "
        "where id = @id::uuid and status = 'running'",
      ),
      parameters: {'id': jobId},
    );
  }

  @override
  Future<void> completeRecomputeJob(
    String jobId,
    Map<String, Object?> report,
  ) async {
    await _connection.execute(
      Sql.named('''
update public.recompute_job set status = 'done', report = @report::jsonb
where id = @id::uuid
'''),
      parameters: {'id': jobId, 'report': jsonEncode(report)},
    );
  }

  @override
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  }) async {
    await _connection.execute(
      Sql.named('''
update public.recompute_job set status = 'failed',
  report = jsonb_build_object('error', @error, 'changes', @changes::jsonb)
where id = @id::uuid
'''),
      parameters: {'id': jobId, 'error': error, 'changes': jsonEncode(changes)},
    );
  }

  @override
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  }) async {
    final result = await _connection.execute(
      Sql.named('''
insert into public.recompute_job (scope, reason, priority)
values (@scope::jsonb, @reason, @priority)
returning id::text
'''),
      parameters: {
        'scope': jsonEncode(scope),
        'reason': reason,
        'priority': priority,
      },
    );
    return result.first.first! as String;
  }

  @override
  Future<int> requeueRunningJobs() async {
    final result = await _connection.execute('''
update public.recompute_job set status = 'queued'
where status = 'running'
returning id
''');
    return result.length;
  }

  @override
  Future<String> tournamentStatus(String tournamentId) async {
    final result = await _connection.execute(
      Sql.named(
        'select status::text from public.tournament where id = @t::uuid',
      ),
      parameters: {'t': tournamentId},
    );
    return result.first.first! as String;
  }

  @override
  Future<String?> cursorCoreVersion(String tournamentId) async {
    final result = await _connection.execute(
      Sql.named('''
select core_version from public.worker_cursor where tournament_id = @t::uuid
'''),
      parameters: {'t': tournamentId},
    );
    if (result.isEmpty) return null;
    return result.first.first! as String;
  }

  @override
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  ) async {
    await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      await tx.execute(
        Sql.named('''
update public.worker_cursor set core_version = @cv
where tournament_id = @t::uuid
'''),
        parameters: {'cv': coreVersion, 't': tournamentId},
      );
    });
  }

  @override
  Future<List<String>> openStagesOf(String tournamentId) async {
    final result = await _connection.execute(
      Sql.named('''
select id::text as id from public.stage
where tournament_id = @t::uuid and started_at is not null
'''),
      parameters: {'t': tournamentId},
    );
    return [for (final row in result) row.toColumnMap()['id'] as String];
  }

  @override
  Future<String?> randomOpenStage() async {
    final result = await _connection.execute('''
select s.id::text as id from public.stage s
join public.tournament t on t.id = s.tournament_id
where s.started_at is not null and s.lifecycle <> 'published'
  and t.status not in ('closed', 'archived')
order by random()
limit 1
''');
    if (result.isEmpty) return null;
    return result.first.first! as String;
  }

  @override
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline() async {
    final result = await _connection.execute('''
select id::text as id, params
from public.tournament_discipline
where params_validated_hash is null and params_errors is null
limit 1
''');
    if (result.isEmpty) return null;
    final row = result.first.toColumnMap();
    return DisciplineParamsRow(
      id: row['id'] as String,
      params: _asMap(row['params']),
    );
  }

  @override
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  ) async {
    await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      await tx.execute(
        Sql.named('''
update public.tournament_discipline
set params_validated_hash = @hash
where id = @id::uuid and params = @params::jsonb
'''),
        parameters: {'hash': hash, 'id': id, 'params': jsonEncode(params)},
      );
    });
  }

  @override
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  ) async {
    await _connection.runTx((tx) async {
      await projBegin(tx, epoch);
      await tx.execute(
        Sql.named('''
update public.tournament_discipline
set params_errors = @errors::jsonb
where id = @id::uuid and params = @params::jsonb
'''),
        parameters: {
          'errors': jsonEncode(errors),
          'id': id,
          'params': jsonEncode(params),
        },
      );
    });
  }

  @override
  Future<List<ProtestCase>> protestsOfStage(String stageId) async {
    final caseRows = await _connection.execute(
      Sql.named('''
select pc.filed_event_id::text as filed_event_id, pc.unit_id::text as unit_id,
       pc.status, pc.id::text as id, sd.protest_deadline
from public.protest_case pc
join public.result_unit_side sd
  on sd.unit_id = pc.unit_id and sd.side = pc.side
where pc.stage_id = @s::uuid
order by pc.id
'''),
      parameters: {'s': stageId},
    );
    if (caseRows.isEmpty) return const [];
    // Подписи всех протестов этапа — одним запросом в пределах турнира.
    final signatureRows = await _connection.execute(
      Sql.named('''
select pc.id::text as protest_id, $_eventColumns
from public.protest_case pc
join public.event_log l
  on l.tournament_id = pc.tournament_id
 and l.type = 'protest.decision_signed'
 and l.payload ->> 'protest_id' = pc.id::text
where pc.stage_id = @s::uuid and nysana_private.admitted(l)
order by l.tx_id, l.seq
'''),
      parameters: {'s': stageId},
    );
    final signaturesOf = <String, List<StoredEvent>>{};
    for (final r in signatureRows) {
      final m = r.toColumnMap();
      (signaturesOf[m['protest_id'] as String] ??= []).add(_toStoredEvent(m));
    }
    return [
      for (final row in caseRows)
        for (final c in [row.toColumnMap()])
          ProtestCase(
            filedEventId: c['filed_event_id'] as String,
            unitId: c['unit_id'] as String,
            status: c['status'] as String,
            deadline: (c['protest_deadline'] as DateTime?)?.toUtc(),
            signatures: signaturesOf[c['id'] as String] ?? const [],
          ),
    ];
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

  /// Строка `proj_protest`, как её вернула БД (§7): `deadline` приходит
  /// `DateTime` (`timestamptz`), а `canonicalJson` такое не кодирует
  /// (`packages/core/lib/src/util/canonical_json.dart`) — здесь она
  /// конвертируется в ту же строку ISO-8601 UTC, что пишет
  /// `protests.protestRowsOf`, чтобы диф сравнивал одинаковые типы.
  Map<String, Object?> _protestRowFromDb(ResultRow r) {
    final row = r.toColumnMap();
    final deadline = row['deadline'] as DateTime?;
    return {...row, 'deadline': deadline?.toUtc().toIso8601String()};
  }

  StageMatch _toStageMatch(Map<String, dynamic> row) => StageMatch(
    matchId: row['id'] as String,
    kind: row['kind'] as String,
    round: row['round'] as int,
    position: row['position'] as int,
  );

  /// jsonb из драйвера — в форме ядра ([normalizeJson]): jsonb хранит
  /// `1.0` как есть, а на VM это `double`, который проверка ядра отвергла бы
  /// (в JS это `int`) — событие приняли бы БД и клиент, но не воркер.
  Map<String, Object?> _asMap(Object? v) =>
      v == null ? const {} : normalizeJson(v)! as Map<String, Object?>;

  /// Колонки проекций, которые несут jsonb, а не скаляр (§7 — очки/сетка
  /// хранят структуры ядра как есть) — им нужен `::jsonb` и текст через
  /// `jsonEncode`, а не сырое значение параметра. Общее для всех таблиц,
  /// кроме `proj_stage_status.flags`, которая, в отличие от `proj_unit_score
  /// .flags`, не jsonb, а `text[]` — её пишет отдельно [_upsertStageStatus].
  static const _jsonbColumns = {
    'arrows',
    'tiebreak',
    'state',
    'live',
    'breakdown',
    'flags',
    'signatures',
  };

  static const _uuidColumns = {
    'stage_id',
    'entry_id',
    'unit_id',
    'match_id',
    'competition_id',
    'tournament_id',
    'winner_entry',
    'entry1',
    'entry2',
    'protest_event_id',
  };

  /// `proj_protest.deadline` (§7) — единственная `timestamptz`-колонка среди
  /// всех проекций: приходит как ISO-8601 UTC строка (`protests
  /// .protestRowsOf`/[_protestRowFromDb] уже привели `DateTime` к ней ради
  /// `canonicalJson`, который `DateTime` не кодирует), поэтому ей, как и
  /// `_uuidColumns`, нужен явный `::timestamptz` — без него Postgres читал бы
  /// параметр как `text`, а не как значение времени.
  static const _timestamptzColumns = {'deadline'};

  String _castFor(String column) {
    if (_jsonbColumns.contains(column)) return '::jsonb';
    if (_uuidColumns.contains(column)) return '::uuid';
    if (_timestamptzColumns.contains(column)) return '::timestamptz';
    return '';
  }

  Object? _paramFor(String column, Object? value) =>
      _jsonbColumns.contains(column) && value != null
      ? jsonEncode(value)
      : value;

  /// Удаляет строки [table] по значениям первичного ключа [pk] в [keys]
  /// (§7: строка, которой больше нет в выходе ядра, удаляется в той же
  /// транзакции) — один `delete` на строку, число строк одного этапа мало
  /// (десятки, не тысячи), лишняя пакетная SQL не окупается здесь.
  Future<void> _deleteRows(
    Session tx,
    String table,
    List<String> pk,
    List<Map<String, Object?>>? keys,
  ) async {
    if (keys == null || keys.isEmpty) return;
    final where = [for (final c in pk) '$c = @$c${_castFor(c)}'].join(' and ');
    for (final key in keys) {
      await tx.execute(
        Sql.named('delete from public.$table where $where'),
        parameters: {for (final c in pk) c: _paramFor(c, key[c])},
      );
    }
  }

  /// Upsert изменившихся строк [table] (§7). [rows] несут все свои колонки,
  /// кроме `tournament_id`: `ProjectionSet` его не знает (`fold` видит только
  /// один этап, не турнир), поэтому здесь он всегда доливается из
  /// [tournamentId] — `proj_guard`/`aa_set_org` (§2 доп. подпроекта 2)
  /// заполняют `org_id`/проверяют роль сами, `tournament_id` в `set` не
  /// входит: колонка неизменяема (`set_org_from_tournament`), а здесь она и
  /// так одна и та же на каждую запись строки.
  Future<void> _upsertRows(
    Session tx,
    String table,
    List<String> pk,
    List<Map<String, Object?>>? rows,
    String tournamentId,
  ) async {
    if (rows == null || rows.isEmpty) return;
    for (final raw in rows) {
      final row = {...raw, 'tournament_id': tournamentId};
      final cols = row.keys.toList();
      final updateCols = [
        for (final c in cols)
          if (!pk.contains(c) && c != 'tournament_id') c,
      ];
      final colList = cols.join(', ');
      final valuesList = [for (final c in cols) '@$c${_castFor(c)}'].join(', ');
      final setList = [
        for (final c in updateCols) '$c = excluded.$c',
      ].join(', ');
      await tx.execute(
        Sql.named('''
insert into public.$table ($colList)
values ($valuesList)
on conflict (${pk.join(', ')}) do update set $setList
'''),
        parameters: {for (final c in cols) c: _paramFor(c, row[c])},
      );
    }
  }

  /// `proj_stage_status` (§7): всегда upsert, никогда delete — у этапа без
  /// единой строки в других таблицах (например, свежепровалившаяся свёртка)
  /// всё равно есть своя строка статуса (курсор, флаги, ошибка). `flags` —
  /// `text[]`, не jsonb (в отличие от `proj_unit_score.flags`): `TypedValue
  /// (Type.textArray, ...)`, а не `jsonEncode`.
  Future<void> _upsertStageStatus(Session tx, StageWrite w) async {
    await tx.execute(
      Sql.named('''
insert into public.proj_stage_status
  (stage_id, tournament_id, cursor_tx, cursor_seq, computed_at_stage_event_no,
   flags, error, computed_at_seq, core_version)
values
  (@stage_id::uuid, @tournament_id::uuid, @cursor_tx::xid8, @cursor_seq,
   @computed_at_stage_event_no, @flags, @error, @computed_at_seq, @core_version)
on conflict (stage_id) do update set
  cursor_tx = excluded.cursor_tx,
  cursor_seq = excluded.cursor_seq,
  computed_at_stage_event_no = excluded.computed_at_stage_event_no,
  flags = excluded.flags,
  error = excluded.error,
  computed_at_seq = excluded.computed_at_seq,
  core_version = excluded.core_version
'''),
      parameters: {
        'stage_id': w.stageId,
        'tournament_id': w.tournamentId,
        'cursor_tx': w.cursor.txId,
        'cursor_seq': w.cursor.seq,
        'computed_at_stage_event_no': w.computedAtStageEventNo,
        'flags': TypedValue(Type.textArray, w.flags),
        'error': w.error,
        'computed_at_seq': w.computedAtSeq,
        'core_version': w.coreVersion,
      },
    );
  }

  Future<bool> _isPublicTournament(Session tx, String tournamentId) async {
    final r = await tx.execute(
      Sql.named(
        "select visibility = 'public' from public.tournament "
        'where id = @t::uuid',
      ),
      parameters: {'t': tournamentId},
    );
    return r.first.first! as bool;
  }

  /// Рассылка внутри переданной транзакции [tx] (§4, §8): сообщение
  /// становится видимым только вместе с коммитом строк, которые его вызвали.
  /// Через `nysana_private.worker_broadcast` (`20260925000200_worker_
  /// broadcast.sql`), а не `realtime.send` напрямую — nysana_worker не может
  /// вставить строку в `realtime.messages` сама (см. эту миграцию); payload/
  /// канал/момент отправки те же, что были бы у прямого вызова.
  /// `private: true` для обоих каналов — то же, чем уже пользуются
  /// `after_broadcast`/`apply_timer` (`20260924002100_public_realtime.sql`,
  /// задача db-подпроекта) для служебного и публичного каналов
  /// соответственно: именно `private = true` заставляет Realtime применять
  /// RLS-политики `nysana_public_channel`/`nysana_staff_channel` на
  /// `realtime.messages` (они и решают, кто что видит; `false` обошёл бы их).
  Future<void> _send(Session tx, ChannelMessage m) async {
    await tx.execute(
      Sql.named(
        'select nysana_private.worker_broadcast'
        "(@payload::jsonb, 'projection', @topic, true)",
      ),
      parameters: {'payload': jsonEncode(m.payload), 'topic': m.channel},
    );
  }

  @override
  Future<String?> schemaVersion() async {
    final result = await _connection.execute(
      "select value #>> '{}' from public.platform_setting "
      "where key = 'schema_version'",
    );
    return result.isEmpty ? null : result.first.first as String?;
  }

  @override
  Future<List<String>> cursorTournaments() async {
    final result = await _connection.execute(
      'select tournament_id::text from public.worker_cursor '
      'order by tournament_id',
    );
    return [for (final row in result) row.first! as String];
  }

  @override
  Future<HealthStats> healthStats() async {
    final lags = await _connection.execute('''
select t.id::text as id,
       coalesce((extract(epoch from now() - first_unread.at) * 1000)::bigint, 0)
         as cursor_lag_ms,
       coalesce((extract(epoch from now() - held.at) * 1000)::bigint, 0)
         as horizon_age_ms
from public.tournament t
left join public.worker_cursor c on c.tournament_id = t.id
left join lateral (
  select l.server_received_at as at from public.event_log l
  where l.tournament_id = t.id
    and (l.tx_id, l.seq) > (coalesce(c.cursor_tx, '0'::xid8), coalesce(c.cursor_seq, 0))
    and l.ingest_status <> 'rejected'
  order by l.tx_id, l.seq
  limit 1
) first_unread on true
left join lateral (
  select l.server_received_at as at from public.event_log l
  where l.tournament_id = t.id
    and l.tx_id >= pg_snapshot_xmin(pg_current_snapshot())
  order by l.tx_id, l.seq
  limit 1
) held on true
where t.status not in ('closed', 'archived')
order by t.id
''');
    final counts = await _connection.execute('''
select
  (select count(*) from public.proj_stage_status where error is not null)::int,
  (select count(*) from public.event_log l
     where l.ingest_status = 'quarantined'
       and not exists (select 1 from public.quarantine_outcome q
                       where q.event_id = l.event_id))::int,
  (select count(*) from public.recompute_job where status = 'queued')::int
''');
    final row = counts.first;
    var horizonAgeMs = 0;
    final tournaments = <TournamentLag>[];
    for (final r in lags) {
      final m = r.toColumnMap();
      final held = m['horizon_age_ms']! as int;
      if (held > horizonAgeMs) horizonAgeMs = held;
      tournaments.add(
        TournamentLag(
          id: m['id']! as String,
          cursorLagMs: m['cursor_lag_ms']! as int,
        ),
      );
    }
    return HealthStats(
      horizonAgeMs: horizonAgeMs,
      tournaments: tournaments,
      stagesWithError: row[0]! as int,
      quarantineOpen: row[1]! as int,
      recomputeQueued: row[2]! as int,
    );
  }
}
