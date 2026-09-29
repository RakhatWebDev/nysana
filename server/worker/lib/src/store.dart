import 'model.dart';

/// Строка `match` этапа (§6: слот сетки → `match_id`).
final class StageMatch {
  const StageMatch({
    required this.matchId,
    required this.kind,
    required this.round,
    required this.position,
  });

  final String matchId;

  /// main | third.
  final String kind;
  final int round;
  final int position;
}

/// Один этап турнира, как его видит цикл (`loop`, задача 10) при сборке
/// меж-этапных данных и распространении «грязноты» (§5.2 п.3, решение
/// контролёра после ревью задач 7–8): `competitionId`/`seq`/`kind` находят
/// квалификационный этап той же программы для сетки (`seq == stageSeq - 1`)
/// и обе программы турнира для командного зачёта; `tournamentDisciplineId`
/// (не в исходном списке полей задания, но без него нельзя понять, каких
/// этапов касаются `rules.approve`/`rules.reapproval_signed` — их payload
/// несёт только `tournament_discipline_id`, §3 доп. подпроекта 3) находит
/// все этапы дисциплины, которую переутвердили.
final class StageMeta {
  const StageMeta({
    required this.stageId,
    required this.competitionId,
    required this.tournamentDisciplineId,
    required this.seq,
    required this.kind,
  });

  final String stageId;
  final String competitionId;
  final String tournamentDisciplineId;
  final int seq;

  /// qualification | elimination | aggregate.
  final String kind;
}

/// Всё, что нужно ядру для полной свёртки этапа (§6): заморожённый на
/// `stage.started` состав и сетка, параметры дисциплины, действующие
/// события. Снимок под конкретный вид ядра (`QualificationSnapshot` и т.
/// п.) собирает модуль `snapshot` — здесь только сырые данные из БД,
/// `WorkerStore.stageInputs` возвращает `null`, если у этапа нет
/// действующего `stage.started`.
final class StageInputs {
  const StageInputs({
    required this.stageId,
    required this.tournamentId,
    required this.competitionId,
    required this.stageKind,
    required this.stageSeq,
    required this.stageParams,
    required this.disciplineParams,
    required this.fieldEntryIds,
    required this.matches,
    required this.events,
  });

  final String stageId;
  final String tournamentId;
  final String competitionId;

  /// qualification | elimination | aggregate (`stage.kind`).
  final String stageKind;
  final int stageSeq;
  final Map<String, Object?> stageParams;

  /// `tournament_discipline.params` дисциплины программы этапа.
  final Map<String, Object?> disciplineParams;

  /// `stage_field` — заморожённый на `stage.started` состав.
  final List<String> fieldEntryIds;

  /// `match` этапа (для сеток; пусто вне elimination).
  final List<StageMatch> matches;

  /// Действующие события этапа (`admittedEventsOfStage`), по `(tx_id, seq)`.
  final List<StoredEvent> events;
}

/// Одно задание очереди пересчёта (§5.3/§9 доп. подпроекта 3,
/// `public.recompute_job`), как его берёт `recompute.RecomputeQueue` —
/// [WorkerStore.claimRecomputeJob] уже перевело его в `status = 'running'`.
/// `priority`/`created_at`/`status`/`report` не нужны за пределами store —
/// очередь и результат ведёт сам store через
/// [WorkerStore.completeRecomputeJob]/[WorkerStore.failRecomputeJob].
final class RecomputeJob {
  const RecomputeJob({
    required this.id,
    required this.scope,
    required this.reason,
    required this.priority,
  });

  final String id;

  /// Содержимое зависит от [reason] (§9): `rules_reapproved` (ставит триггер
  /// приёма) несёт `tournament_discipline_id`/`from_version`/`to_version`/
  /// `stages: [{stage_id, lifecycle_before}, …]`; `core_version`/`self_check`
  /// (ставит сам воркер) — `stages: [stageId, …]` или `stage_id` (одно
  /// значение); `operator` — что вставил оператор SQL-запросом, включая,
  /// возможно, `force: true`/`reason: '…'` для архивного турнира (§9: «запись
  /// архивных проекций — только если в scope задания `force: true` и указан
  /// `reason`» — это поле `scope`, не одноимённая колонка `recompute_job.
  /// reason`, которая здесь — [reason] этого класса).
  final Map<String, Object?> scope;

  /// rules_reapproved | core_version | operator | self_check.
  final String reason;

  /// `recompute_job.priority` — a continuation job spawned by a budget-cut
  /// [WorkerStore] job (§5.2 п.7, `recompute.RecomputeQueue.recomputeStep`
  /// fix round 1) carries the same priority as the job it continues, so it
  /// does not lose its place in the queue.
  final int priority;
}

/// Текущие строки проекций этапа (§7) — снимок, записанный предыдущей
/// сверткой, для сравнения с новой при записи (`writeStage`). Ключ — имя
/// таблицы (`proj_unit_score`, `proj_standing`, …), значение — её строки как
/// в БД. Сборка дифа — забота модуля `projection` (последующая задача).
/// Строки проекций одной свёртки этапа, по таблице (§7). Ключ, которого нет
/// в [tables], означает «эта свёртка таблицу не ведёт» — диф (`projection.
/// diffStage`, Task 9) её не трогает, ни upsert, ни delete; пустой список —
/// «строк больше нет», диф удаляет всё, что было записано для этапа раньше
/// (решение контролёра после ревью задач 7–8, см. `task-9-brief.md`).
/// [has] различает эти два случая; `tables[x]`/`operator []` — нет
/// (`null`/`[]` выглядят одинаково пусто), так что дифу нужен именно [has].
final class ProjectionSet {
  const ProjectionSet({this.tables = const {}});

  /// Свёртка этапа упала (§5.5, §12): единственная строка `proj_stage_status`
  /// с текстом исключения и без строк остальных таблиц (только эта таблица
  /// входит в [tables]) — `fold.foldStage` ловит исключение ядра, а не роняет
  /// цикл. Несёт все свои `not null`-колонки (`journal.sql`), иначе строка
  /// не вставится: `computedAtSeq`/`computedAtStageEventNo`/`coreVersion` —
  /// те же значения, что были бы у успешной свёртки этих же событий.
  factory ProjectionSet.error(
    String stageId,
    String message,
    StackTrace st, {
    required int computedAtSeq,
    required int computedAtStageEventNo,
    required String coreVersion,
  }) => ProjectionSet(
    tables: {
      'proj_stage_status': [
        {
          'stage_id': stageId,
          'flags': const <String>[],
          'error': '$message\n$st',
          'computed_at_seq': computedAtSeq,
          'computed_at_stage_event_no': computedAtStageEventNo,
          'core_version': coreVersion,
        },
      ],
    },
  );

  final Map<String, List<Map<String, Object?>>> tables;

  /// `true` — эта свёртка ведёт [table] (даже если сейчас в ней нет строк);
  /// `false` — таблица вообще не часть этого результата, диф её не трогает.
  bool has(String table) => tables.containsKey(table);

  List<Map<String, Object?>> operator [](String table) =>
      tables[table] ?? const [];
}

/// Сообщение в канал (§8: `t:{tid}:public` или `t:{tid}:staff`), отправляется
/// в той же транзакции, что и запись проекций — уходит только после коммита.
/// Собирается модулем `broadcast` (задача 9) из уже готового [StageWrite];
/// решение «публиковать ли в публичный канал» (только турниры `public`)
/// требует чтения `tournament.visibility`, которого чистая сборка payload не
/// делает — это решение принимает `PgStore.writeStage`.
final class ChannelMessage {
  const ChannelMessage({required this.channel, required this.payload});

  final String channel;
  final Map<String, Object?> payload;
}

/// Один результат свёртки этапа (§5.2, §7) для `WorkerStore.writeStage`:
/// позиция курсора на момент свёртки, статус этапа и изменившиеся строки
/// проекций для одной короткой транзакции. Собирает его `projection.
/// diffStage` (задача 9) из пары [ProjectionSet] (свежей свёртки и того, что
/// уже в БД); здесь только контейнер данных — сама запись и рассылка каналов
/// (`broadcast`) — забота `WorkerStore.writeStage`.
final class StageWrite {
  const StageWrite({
    required this.stageId,
    required this.tournamentId,
    required this.cursor,
    required this.computedAtSeq,
    required this.computedAtStageEventNo,
    required this.coreVersion,
    this.flags = const [],
    this.error,
    this.upserts = const {},
    this.deletes = const {},
  });

  final String stageId;
  final String tournamentId;

  /// Позиция турнирного курсора на момент свёртки
  /// (`proj_stage_status.cursor_tx`/`cursor_seq`, §5.2).
  final Cursor cursor;

  /// `proj_stage_status.computed_at_seq` — последний `seq` свёрнутых событий
  /// этапа; несёт также каждое сообщение в канал (§8).
  final int computedAtSeq;

  /// `proj_stage_status.computed_at_stage_event_no` — последний
  /// `stage_event_no` этапа.
  final int computedAtStageEventNo;
  final String coreVersion;

  /// `proj_stage_status.flags` — строки `'<код>:<ссылка>'`.
  final List<String> flags;

  /// `proj_stage_status.error` — текст исключения ядра, если свёртка упала.
  final String? error;

  /// Таблица → строки для upsert (значения несут свой первичный ключ, кроме
  /// `tournament_id` — его подставляет `PgStore.writeStage` из [tournamentId]
  /// перед записью: строки [ProjectionSet] его не несут, `fold` видит только
  /// один этап).
  final Map<String, List<Map<String, Object?>>> upserts;

  /// Таблица → значения первичных ключей строк для удаления (строк, которых
  /// больше нет в выходе ядра).
  final Map<String, List<Map<String, Object?>>> deletes;
}

/// Строка `tournament_discipline` без проверки параметров (§10 доп.
/// подпроекта 3, задача 12): `params_validated_hash is null and
/// params_errors is null`. [params] несёт ровно то значение, что было
/// прочитано вместе с [id] — `WorkerStore.setParamsValidated`/
/// [WorkerStore.setParamsErrors] сверяют его назад в `where params = …`
/// (условная запись: изменились между чтением и записью — не пишет ничего).
final class DisciplineParamsRow {
  const DisciplineParamsRow({required this.id, required this.params});

  final String id;
  final Map<String, Object?> params;
}

/// Одна строка `protest_case` этапа, как её видит воркер (§7: `proj_protest`
/// — «зеркало `protest_case` + подписи из журнала»), для сборки `proj_protest`
/// в `protests.protestRowsOf` — здесь только сырые данные из БД, ту сборку
/// (последняя подпись каждого человека, канонический порядок) этот класс сам
/// не делает.
final class ProtestCase {
  const ProtestCase({
    required this.filedEventId,
    required this.unitId,
    required this.status,
    required this.deadline,
    required this.signatures,
  });

  /// `protest_case.filed_event_id` — событие подачи, первичный ключ
  /// `proj_protest.protest_event_id` (§7).
  final String filedEventId;
  final String unitId;

  /// `protest_case.status` (open | disagreement | decided) — уже посчитан
  /// триггером приёма (`nysana_private.protest_tally`, §2.5 доп. подпроекта
  /// 2); воркер его не пересчитывает, только зеркалит (глобальное
  /// ограничение: «никакой логики подсчёта в воркере»).
  final String status;

  /// `result_unit_side.protest_deadline` стороны протеста (§7: «дедлайн
  /// стороны», сам дедлайн проверяет триггер приёма, не воркер) — `null`, если
  /// у этапа нет окна протеста.
  final DateTime? deadline;

  /// Действующие `protest.decision_signed` этого протеста (`nysana_private.
  /// admitted`), в порядке `(tx_id, seq)` журнала — `protests.protestRowsOf`
  /// сводит их к последней подписи каждого `author_person_id` и канонически
  /// сортирует список.
  final List<StoredEvent> signatures;
}

/// Отставание курсора одного турнира для `/health` (§11): `now()` минус
/// `server_received_at` первого непрочитанного события выше `worker_cursor`
/// (0 — всё прочитано).
final class TournamentLag {
  const TournamentLag({required this.id, required this.cursorLagMs});

  final String id;
  final int cursorLagMs;
}

/// Значения из БД для `/health`/`/metrics` (§11, задача 14) — все возрасты
/// считает сама БД (`now()`), не часы воркера.
final class HealthStats {
  const HealthStats({
    required this.horizonAgeMs,
    required this.tournaments,
    required this.stagesWithError,
    required this.quarantineOpen,
    required this.recomputeQueued,
  });

  /// `now()` минус `server_received_at` самого старого видимого события,
  /// которое ещё не ниже горизонта (`tx_id >= pg_snapshot_xmin`) — сколько
  /// горизонт уже держит события от цикла; 0 — не держит ничего.
  final int horizonAgeMs;

  /// Незакрытые турниры (не `closed`/`archived`).
  final List<TournamentLag> tournaments;

  /// Строки `proj_stage_status` с `error is not null`.
  final int stagesWithError;

  /// События в карантине без исхода в `quarantine_outcome`.
  final int quarantineOpen;

  /// `recompute_job` со `status = 'queued'`.
  final int recomputeQueued;
}

/// Весь SQL воркера (§2 доп. подпроекта 3): реализация на Postgres
/// (`PgStore`) и подмена в памяти для модульных тестов (`MemoryStore`,
/// `test/support`).
abstract interface class WorkerStore {
  /// Турниры, у которых есть события выше `worker_cursor` ниже горизонта,
  /// либо нет строки `worker_cursor` (§5.2, шаг 2).
  Future<List<String>> tournamentsWithWork();

  /// Текущая позиция курсора турнира (`worker_cursor.cursor_tx/cursor_seq`),
  /// откуда `loop.WorkerLoop` продолжает чтение [readAbove] (§5.2, шаг 2).
  /// `null` — строки `worker_cursor` ещё нет (турнир не тронут ни разу).
  Future<Cursor?> currentCursor(String tournamentId);

  /// События турнира выше [after] (или с начала журнала, если `null`),
  /// строго ниже горизонта, по `(tx_id, seq)`, не более [limit] штук (§5.2,
  /// шаг 2). Возвращает сами события и курсор последней отданной строки
  /// (`null`, если ничего не отдано).
  Future<(List<StoredEvent>, Cursor?)> readAbove(
    String tournamentId,
    Cursor? after, {
    int limit = 500,
  });

  /// Действующие события этапа (`nysana_private.admitted`) строго ниже
  /// горизонта, по `(tx_id, seq)` — вход полной свёртки (§5.2, шаг 5). Выше
  /// горизонта событие ещё может обогнать незавершённую транзакцию с меньшим
  /// `tx_id`: курсор пересчёта по такому событию скрыл бы её от
  /// `stage_fresh`; такие события свернёт следующий проход.
  Future<List<StoredEvent>> admittedEventsOfStage(String stageId);

  /// Снимок этапа для ядра (§6). `null`, если у этапа нет действующего
  /// `stage.started`.
  Future<StageInputs?> stageInputs(String stageId);

  /// Строки проекций этапа, записанные предыдущей сверткой (§7), для дифа.
  Future<ProjectionSet> currentProjections(String stageId);

  /// Одна транзакция: `nysana_private.proj_begin(epoch)`, диф
  /// [StageWrite.upserts]/[StageWrite.deletes], `proj_stage_status`,
  /// сообщения в каналы (§5.2, шаг 6; §8). Бросает `StaleEpoch`, если
  /// `proj_begin` не совпал с эпохой аренды.
  Future<void> writeStage(int epoch, StageWrite w);

  /// `worker_cursor` турнира — новая позиция и версия ядра, в той же
  /// транзакции, начатой `proj_begin(epoch)` (§5.2, шаг 6; §3).
  Future<void> advanceCursor(
    int epoch,
    String tournamentId,
    Cursor c,
    String coreVersion,
  );

  // Методы ниже нужны циклу (`loop`, задача 10) для меж-этапной сборки и
  // распространения «грязноты» (решение контролёра после ревью задач 7–8:
  // `buildSnapshot` видит только один этап, эту сборку делает цикл) — сам
  // список полей был в задании только для одного из них (`stagesOf
  // Tournament`), остальные два добавлены по необходимости, см. отчёт.

  /// Этапы турнира с `competition_id`/`seq`/`kind` (и, вдобавок,
  /// `tournament_discipline_id` — см. [StageMeta]): цикл ищет по ним
  /// квалификационный этап программы для сетки, обе программы турнира для
  /// командного зачёта и этапы дисциплины для `rules.approve`/`rules.
  /// reapproval_signed`.
  Future<List<StageMeta>> stagesOfTournament(String tournamentId);

  /// Этапы событий, отпущенных из карантина резолюцией [resolutionEventId]
  /// (`quarantine.resolved`, исход `accept` — §5.2 п.3: «этапы его выбранных
  /// событий»). `quarantine.resolved` — событие уровня турнира без своего
  /// `stage_id` (§2.8/`event_type_rules`), поэтому это не поле события, а
  /// join `quarantine_outcome` → `event_log` по `resolution_event_id`.
  Future<List<String>> releasedStagesOf(String resolutionEventId);

  /// entry_id → ключ группы (`TeamStandingParams.groupBy`: `delegation` —
  /// `entry.delegation_id`, `country` — `delegation.country`) для всех заявок
  /// турнира [tournamentId] (§6: «источники — итоговые места программ
  /// турнира», группировка командного зачёта пересекает все программы).
  Future<Map<String, String>> entryGroups(String tournamentId, String groupBy);

  // Методы ниже — очередь пересчёта и версия ядра турнира (§5.3, §9, §3,
  // задача 11: `recompute.RecomputeQueue`).

  /// Одно задание `status = 'queued'` (по `priority desc, created_at`),
  /// атомарно переведённое в `status = 'running'` (`for update skip locked`
  /// — §9: «берёт одно задание»). `null` — очередь пуста.
  ///
  /// В транзакции, начатой `proj_begin(epoch)` (финальное ревью): зомби, уже
  /// потерявший аренду, не заберёт задание после `requeueRunningJobs` нового
  /// главного — бросает `StaleEpoch`.
  Future<RecomputeJob?> claimRecomputeJob(int epoch);

  /// Задание [jobId] снова `queued` (было `running`): временная ошибка БД
  /// посреди пересчёта (§12 — повтор, а не `failed`).
  Future<void> requeueRecomputeJob(String jobId);

  /// Задание пересчёта выполнено (§9): `status = 'done'`, `report` — список
  /// официальных изменений (`{'changes': [...]}`, пусто — изменений не было).
  Future<void> completeRecomputeJob(String jobId, Map<String, Object?> report);

  /// Задание пересчёта упало (§9): `status = 'failed'`, `report =
  /// {'error': error, 'changes': changes}` — [changes] несёт официальные
  /// изменения этапов, уже успевших записаться до сбоя (fix round 1,
  /// Minor): те строки реально записаны в БД, отчёт не должен их скрывать,
  /// даже если задание в целом провалилось.
  Future<void> failRecomputeJob(
    String jobId,
    String error, {
    List<Map<String, Object?>> changes = const [],
  });

  /// Новое задание пересчёта: `core_version`/`self_check` ставит сам воркер
  /// (§3, §9) — задания `rules_reapproved`/`operator` ставит только БД
  /// (триггер приёма/оператор), воркер их сам не вставляет. Возвращает id
  /// новой строки — нужен продолжению бюджетно прерванного задания (fix
  /// round 1, п.2), чтобы записать `report.continued_as`.
  Future<String> enqueueRecomputeJob({
    required Map<String, Object?> scope,
    required String reason,
    int priority = 0,
  });

  /// Задания `status = 'running'`, оставшиеся от предыдущего главного
  /// экземпляра (смена лидерства/падение процесса — fix round 1, п.3):
  /// возвращает их в очередь (`status = 'queued'`), возвращает число строк.
  /// `main` (задача 14) вызывает это сразу после захвата аренды (смены
  /// эпохи), до первого `checkCoreVersion`/`recomputeStep` — иначе задание,
  /// прерванное сменой лидерства, зависло бы в `running` навсегда:
  /// `claimRecomputeJob` берёт только `queued`.
  Future<int> requeueRunningJobs();

  /// `tournament.status` (§9: «архив» — `closed`/`archived`, свёртка при
  /// пересчёте без записи, если не задано `scope.force`).
  Future<String> tournamentStatus(String tournamentId);

  /// `worker_cursor.core_version` турнира (§3). `null` — строки ещё нет
  /// (турнир воркер ни разу не трогал).
  Future<String?> cursorCoreVersion(String tournamentId);

  /// Новое значение `worker_cursor.core_version` турнира, в транзакции,
  /// начатой `proj_begin(epoch)` (§3, §5.1 — `worker_cursor` под
  /// `proj_guard`, как и прочие `proj_*`-таблицы). Не трогает
  /// `cursor_tx`/`cursor_seq` — только версию ядра.
  Future<void> setCursorCoreVersion(
    int epoch,
    String tournamentId,
    String coreVersion,
  );

  /// Этапы турнира с действующим `stage.started` (§3: «открытые этапы
  /// турнира» — задание `core_version` встаёт на них; этап без начала не
  /// сворачивается и пересчитывать в нём нечего, §6).
  Future<List<String>> openStagesOf(String tournamentId);

  /// Случайный открытый этап — начатый, не `published`, турнира не
  /// `closed`/`archived` — кандидат самопроверки (§9: «раз в
  /// `selfCheckEvery` итераций случайный открытый этап»). `null` — таких
  /// этапов нет вовсе.
  Future<String?> randomOpenStage();

  // Методы ниже — проверка параметров дисциплин (§10 доп. подпроекта 3,
  // задача 12) и зеркало протестов (§7, задача 13).

  /// Следующая строка `tournament_discipline` без проверки параметров (§10:
  /// `params_validated_hash is null and params_errors is null`) — `null`,
  /// если таких больше нет.
  Future<DisciplineParamsRow?> nextUnvalidatedDiscipline();

  /// `params_validated_hash = [hash]` (§10) — условно: `where id = [id] and
  /// params = [params]` (то же значение, что вернуло [nextUnvalidatedDiscipline]),
  /// иначе ничего не пишет (параметры успели измениться между чтением и
  /// записью — строка будет проверена заново в следующей итерации, §10). В
  /// транзакции, начатой `proj_begin(epoch)` (§4 доп. подпроекта 3 — каждая
  /// пишущая транзакция воркера).
  Future<void> setParamsValidated(
    int epoch,
    String id,
    Map<String, Object?> params,
    String hash,
  );

  /// `params_errors = [errors]` (§10) — та же условная запись, что
  /// [setParamsValidated], для параметров, не прошедших проверку ядра.
  Future<void> setParamsErrors(
    int epoch,
    String id,
    Map<String, Object?> params,
    List<Map<String, Object?>> errors,
  );

  /// Протесты грязного этапа [stageId] (§7: `proj_protest` из `protest_case`
  /// этапа) — сырые данные, сборка строк `proj_protest` в
  /// `protests.protestRowsOf`.
  Future<List<ProtestCase>> protestsOfStage(String stageId);

  // Методы ниже — старт процесса и наблюдаемость (§3, §11, задача 14).

  /// `platform_setting('schema_version')` как строка (§3) — `main` сверяет
  /// её с `expectedSchemaVersion` и выходит с кодом 2 при несовпадении.
  /// `null` — настройки нет.
  Future<String?> schemaVersion();

  /// Турниры со строкой `worker_cursor` — `main` сразу после захвата аренды
  /// вызывает для каждого `RecomputeQueue.checkCoreVersion` (§3), до
  /// первого прохода цикла: `advanceCursor` перезаписывает
  /// `worker_cursor.core_version` текущей версией, и расхождение, не
  /// замеченное до этого, потерялось бы.
  Future<List<String>> cursorTournaments();

  /// Значения `/health`/`/metrics` (§11). Бросает, если БД недоступна —
  /// `http` отвечает 503.
  Future<HealthStats> healthStats();
}
