import 'package:nysana_core/nysana_core.dart';

import 'model.dart';
import 'snapshot.dart';
import 'store.dart';

/// Полная свёртка этапа [snap] ядром по его действующим событиям [admitted]
/// (§5.2 шаг 5, §7) и сборка строк проекций. `own`/`computedAtSeq`/
/// `computedAtStageEventNo` считаются один раз, до `try` — они не зависят от
/// ядра (чистая работа со списком [StoredEvent]) и нужны в обеих ветках:
/// исключение ядра не роняет цикл (§5.5, §12), но `proj_stage_status`
/// получает ровно те же `computed_at_seq`/`computed_at_stage_event_no`/
/// `core_version`, что получила бы успешная свёртка тех же событий — иначе
/// строка не пройдёт `not null` (`journal.sql`) и вообще не вставится.
ProjectionSet foldStage(
  StageSnapshot snap,
  List<StoredEvent> admitted, {
  required String coreVersion,
}) {
  final own = _ownEvents(admitted, snap.stageId);
  final computedAtSeq = _computedAtSeq(own);
  final computedAtStageEventNo = _computedAtStageEventNo(own);
  try {
    return switch (snap) {
      QualSnap() => _foldQualification(
        snap,
        own,
        computedAtSeq,
        computedAtStageEventNo,
        coreVersion,
      ),
      ElimSnap() => _foldElimination(
        snap,
        own,
        computedAtSeq,
        computedAtStageEventNo,
        coreVersion,
      ),
      LeagueSnap() => _foldLeague(
        snap,
        own,
        computedAtSeq,
        computedAtStageEventNo,
        coreVersion,
      ),
      AggregateSnap() => _foldAggregate(
        snap,
        own,
        computedAtSeq,
        computedAtStageEventNo,
        coreVersion,
      ),
    };
  } on Object catch (error, stack) {
    return errorSetFor(
      snap.stageId,
      admitted,
      error,
      stack,
      coreVersion: coreVersion,
    );
  }
}

/// Строка `proj_stage_status` вида «свёртка упала» (§5.5, §12) для этапа
/// [stageId] и его действующих событий [admitted] — общая для [foldStage]'s
/// собственного `catch` (когда падает сама свёртка ядра) и
/// `loop.computeProjectionSet` (когда падает сборка снимка/меж-этапных
/// источников раньше самой свёртки — task-10 review, minor 2: раньше это была
/// вторая, независимая копия того же вычисления в `loop.dart`).
/// `computed_at_seq`/`computed_at_stage_event_no` — тот же максимум по
/// собственным событиям этапа, что дала бы успешная свёртка тех же событий
/// (иначе строка не пройдёт `not null`, `journal.sql`, и вообще не
/// вставится) — оба вызывающих места гарантированно считают его одинаково,
/// раз считают его здесь, один раз.
ProjectionSet errorSetFor(
  String stageId,
  List<StoredEvent> admitted,
  Object error,
  StackTrace stack, {
  required String coreVersion,
}) {
  final own = _ownEvents(admitted, stageId);
  return ProjectionSet.error(
    stageId,
    error.toString(),
    stack,
    computedAtSeq: _computedAtSeq(own),
    computedAtStageEventNo: _computedAtStageEventNo(own),
    coreVersion: coreVersion,
  );
}

ProjectionSet _foldQualification(
  QualSnap snap,
  List<StoredEvent> own,
  int computedAtSeq,
  int computedAtStageEventNo,
  String coreVersion,
) {
  final state = foldQualification(snap.core, [
    for (final e in own) e.toCoreEvent(),
  ]);
  // Нарочно без 'proj_final_ranking': её ключ — (competition_id, entry_id),
  // не stage_id (§7), поэтому ровно один этап конкурса вообще имеет право
  // её вести — сегодня это только этап сетки (`_foldElimination` ниже),
  // когда сетка есть; квалификация не должна начать вести её же и тогда,
  // когда сетки нет — иначе диф этой таблицы для двух этапов одного
  // конкурса читал бы одно и то же (competition-wide) "текущее" состояние
  // независимо и дрался бы сам с собой за delete (см. комментарий у
  // `currentProjections` в `pg_store.dart`, fix round 1). Квалификация
  // конкурса без сетки сегодня просто не производит эту таблицу вовсе —
  // открытый пробел, не конфликт (см. task-9-report.md).
  return ProjectionSet(
    tables: {
      'proj_stage_status': [
        _stageStatusRow(
          stageId: snap.stageId,
          flags: state.flags,
          error: null,
          computedAtSeq: computedAtSeq,
          computedAtStageEventNo: computedAtStageEventNo,
          coreVersion: coreVersion,
        ),
      ],
      'proj_unit_score': _unitScoreRows(
        ledger: state.ledger,
        flags: state.flags,
        unitIds: _unitIdsBySubject(own),
        computedAtSeq: computedAtSeq,
        coreVersion: coreVersion,
      ),
      'proj_standing': _standingRows(
        stageId: snap.stageId,
        state: state,
        computedAtSeq: computedAtSeq,
        coreVersion: coreVersion,
      ),
    },
  );
}

ProjectionSet _foldElimination(
  ElimSnap snap,
  List<StoredEvent> own,
  int computedAtSeq,
  int computedAtStageEventNo,
  String coreVersion,
) {
  final state = foldElimination(snap.core, [
    for (final e in own) e.toCoreEvent(),
  ]);

  final tables = <String, List<Map<String, Object?>>>{
    'proj_stage_status': [
      _stageStatusRow(
        stageId: snap.stageId,
        flags: state.flags,
        error: null,
        computedAtSeq: computedAtSeq,
        computedAtStageEventNo: computedAtStageEventNo,
        coreVersion: coreVersion,
      ),
    ],
    'proj_unit_score': _unitScoreRows(
      ledger: state.ledger,
      flags: state.flags,
      unitIds: _unitIdsBySubject(own),
      computedAtSeq: computedAtSeq,
      coreVersion: coreVersion,
    ),
    'proj_match': _matchRows(state, computedAtSeq, coreVersion),
    'proj_bracket_slot': _bracketSlotRows(
      snap.core.stageId,
      state,
      computedAtSeq,
      coreVersion,
    ),
  };

  // proj_final_ranking входит в результат, только когда есть с чем считать
  // finalRanking (§7): без feeding таблица отсутствует ключом — эта свёртка
  // её не ведёт, диф не должен стирать то, что записал кто-то другой
  // (Task 9: отсутствие ключа ≠ пустой список).
  final feeding = snap.feeding;
  if (feeding != null) {
    final qualification = foldQualification(feeding.snapshot, [
      for (final e in feeding.events) e.toCoreEvent(),
    ]);
    final ranking = finalRanking(
      qualification: qualification,
      elimination: state,
      dsqEffect: snap.core.params.dsqEffect,
    );
    tables['proj_final_ranking'] = ranking == null
        ? const []
        : [
            for (final p in ranking)
              if (p.place != null)
                {
                  'competition_id': snap.competitionId,
                  'entry_id': p.entryId,
                  'place': p.place,
                  'computed_at_seq': computedAtSeq,
                  'core_version': coreVersion,
                },
          ];
  }

  return ProjectionSet(tables: tables);
}

/// Лига (T23): счёт подходов, матчи с туром и мишенью, таблица в
/// `proj_standing` (`total` — очки, `tiebreak` — ЖПС, ТОС, В/Н/П) и, когда
/// все матчи сыграны, итоговые места программы.
ProjectionSet _foldLeague(
  LeagueSnap snap,
  List<StoredEvent> own,
  int computedAtSeq,
  int computedAtStageEventNo,
  String coreVersion,
) {
  final state = foldLeague(snap.core, [for (final e in own) e.toCoreEvent()]);
  return ProjectionSet(
    tables: {
      'proj_stage_status': [
        _stageStatusRow(
          stageId: snap.stageId,
          flags: state.flags,
          error: null,
          computedAtSeq: computedAtSeq,
          computedAtStageEventNo: computedAtStageEventNo,
          coreVersion: coreVersion,
        ),
      ],
      'proj_unit_score': _unitScoreRows(
        ledger: state.ledger,
        flags: state.flags,
        unitIds: _unitIdsBySubject(own),
        computedAtSeq: computedAtSeq,
        coreVersion: coreVersion,
      ),
      'proj_match': [
        for (final m in state.matches)
          {
            'match_id': m.matchId,
            'entry1': m.fixture.entry1,
            'entry2': m.fixture.entry2,
            'state': m.toJson(),
            'status': m.status,
            'winner_entry': switch (m.winnerSide) {
              1 => m.fixture.entry1,
              2 => m.fixture.entry2,
              _ => null,
            },
            'live': m.status == 'in_progress' ? _liveEnd(m) : null,
            'computed_at_seq': computedAtSeq,
            'core_version': coreVersion,
          },
      ],
      'proj_standing': [
        for (final r in state.standing)
          {
            'stage_id': snap.stageId,
            'entry_id': r.entryId,
            'rank': r.place,
            'total': r.points,
            'tiebreak': {
              'sets': r.sets,
              'hits': r.hits,
              'wins': r.wins,
              'draws': r.draws,
              'losses': r.losses,
              'played': r.played,
            },
            'tie_group': null,
            'qualified': false,
            'seed': null,
            'computed_at_seq': computedAtSeq,
            'core_version': coreVersion,
          },
      ],
      'proj_final_ranking': state.finished
          ? [
              for (final r in state.standing)
                {
                  'competition_id': snap.competitionId,
                  'entry_id': r.entryId,
                  'place': r.place,
                  'computed_at_seq': computedAtSeq,
                  'core_version': coreVersion,
                },
            ]
          : const [],
    },
  );
}

/// Текущий подход идущего матча лиги: сыгранные обеими сторонами плюс один.
Map<String, Object?> _liveEnd(LeagueMatchState m) {
  var done = 0;
  for (var i = 0; i < m.ends1.length; i++) {
    if (m.ends1[i] != null && m.ends2[i] != null) done++;
  }
  return {'round': done + 1};
}

ProjectionSet _foldAggregate(
  AggregateSnap snap,
  List<StoredEvent> own,
  int computedAtSeq,
  int computedAtStageEventNo,
  String coreVersion,
) {
  final competitions = <List<FinalPlace>>[];
  // Очки участников программ для `qualification_total` (сумма попаданий в
  // квалификации): из свёртки ядра, не из проекций, и независимо от того,
  // досчитана ли сетка программы; `dsq` сетки при annul_all исключает
  // участника (qualificationTotals).
  final programTotals = <Map<String, int>>[];
  final groupOfEntry = <String, String>{};
  for (final source in snap.sources) {
    final qualification = foldQualification(source.qualification.snapshot, [
      for (final e in source.qualification.events) e.toCoreEvent(),
    ]);
    final elimination = source.elimination == null
        ? null
        : foldElimination(source.elimination!, [
            for (final e in source.eliminationEvents) e.toCoreEvent(),
          ]);
    programTotals.add(
      qualificationTotals(
        qualification: qualification,
        elimination: elimination,
        dsqEffect: source.dsqEffect,
      ),
    );
    final ranking = finalRanking(
      qualification: qualification,
      elimination: elimination,
      dsqEffect: source.dsqEffect,
    );
    if (ranking != null) competitions.add(ranking);
    groupOfEntry.addAll(source.groupOfEntry);
  }
  final rows = teamStanding(
    params: snap.params,
    competitions: competitions,
    programTotals: programTotals,
    groupOfEntry: groupOfEntry,
  );

  final tables = <String, List<Map<String, Object?>>>{
    'proj_stage_status': [
      _stageStatusRow(
        stageId: snap.stageId,
        flags: const [],
        error: null,
        computedAtSeq: computedAtSeq,
        computedAtStageEventNo: computedAtStageEventNo,
        coreVersion: coreVersion,
      ),
    ],
  };
  // Как proj_final_ranking у ElimSnap: без источников эта свёртка не ведёт
  // proj_team_standing вовсе (ключ отсутствует), а не «ведёт и строк нет» —
  // buildSnapshot сегодня всегда отдаёт sources пустым (см. отчёт задачи 7),
  // так что различие пока чисто содержательное, но важно для diffStage.
  if (snap.sources.isNotEmpty) {
    tables['proj_team_standing'] = [
      for (final r in rows)
        {
          'stage_id': snap.stageId,
          'group_key': r.groupKey,
          'rank': r.rank,
          'points': r.points,
          'breakdown': {'medals': r.medals},
          'computed_at_seq': computedAtSeq,
          'core_version': coreVersion,
        },
    ];
  }
  return ProjectionSet(tables: tables);
}

List<StoredEvent> _ownEvents(List<StoredEvent> admitted, String stageId) => [
  for (final e in admitted)
    if (e.stageId == stageId) e,
];

int _computedAtSeq(List<StoredEvent> events) {
  var max = 0;
  for (final e in events) {
    if (e.seq > max) max = e.seq;
  }
  return max;
}

int _computedAtStageEventNo(List<StoredEvent> events) {
  var max = 0;
  for (final e in events) {
    final no = e.stageEventNo;
    if (no != null && no > max) max = no;
  }
  return max;
}

Map<String, Object?> _stageStatusRow({
  required String stageId,
  required List<StageFlag> flags,
  required String? error,
  required int computedAtSeq,
  required int computedAtStageEventNo,
  required String coreVersion,
}) => {
  'stage_id': stageId,
  'flags': [for (final f in flags) '${f.code}:${f.ref}'],
  'error': error,
  'computed_at_seq': computedAtSeq,
  'computed_at_stage_event_no': computedAtStageEventNo,
  'core_version': coreVersion,
};

/// Единица (`result_unit.id`, `StoredEvent.unitId`) по субъекту ядра: берём
/// её с любого `score.entered`/`score.submitted`, несущего `subject` в
/// payload — БД ставит один и тот же `unit_id` на все события одной единицы
/// (§13 доп. подпроекта 2), так что `score.corrected`/`score.voided` той же
/// единицы можно не разбирать.
Map<String, String> _unitIdsBySubject(List<StoredEvent> events) {
  final out = <String, String>{};
  for (final e in events) {
    final unitId = e.unitId;
    if (unitId == null) continue;
    if (e.type != 'score.entered' && e.type != 'score.submitted') continue;
    final subjectJson = e.payload['subject'];
    if (subjectJson is! Map<String, Object?>) continue;
    out[unitKeyOf(parseSubject(subjectJson))] = unitId;
  }
  return out;
}

List<Map<String, Object?>> _unitScoreRows({
  required SubjectLedger ledger,
  required List<StageFlag> flags,
  required Map<String, String> unitIds,
  required int computedAtSeq,
  required String coreVersion,
}) {
  final rows = <Map<String, Object?>>[];
  // Счёт единицы считает ядро (общий с клиентом `unitScores`); здесь —
  // только привязка к `result_unit.id`.
  for (final u in unitScores(ledger, flags)) {
    // Нет ставившего события с payload.subject (только corrected/voided на
    // ещё не виденный ядром субъект) — сирота ядра, единицы для неё нет.
    final unitId = unitIds[u.unitKey];
    if (unitId == null) continue;
    rows.add({
      'unit_id': unitId,
      'side': u.side,
      'arrows': u.arrows,
      'total': u.total,
      'flags': u.flags,
      'computed_at_seq': computedAtSeq,
      'core_version': coreVersion,
    });
  }
  return rows;
}

List<Map<String, Object?>> _standingRows({
  required String stageId,
  required QualificationState state,
  required int computedAtSeq,
  required String coreVersion,
}) {
  final seeds = state.seeds;
  return [
    for (final r in state.standings)
      {
        'stage_id': stageId,
        'entry_id': r.entryId,
        'rank': r.position,
        'total': r.total,
        'tiebreak': r.tiebreak,
        'tie_group': r.tieGroupKey,
        'qualified': r.qualified,
        'seed': seeds != null && seeds.contains(r.entryId)
            ? seeds.indexOf(r.entryId) + 1
            : null,
        'computed_at_seq': computedAtSeq,
        'core_version': coreVersion,
      },
  ];
}

List<Map<String, Object?>> _matchRows(
  EliminationState state,
  int computedAtSeq,
  String coreVersion,
) => [
  for (final m in state.matches)
    {
      'match_id': m.matchId,
      'entry1': m.entry1,
      'entry2': m.entry2,
      'state': m.result.toJson(),
      'status': m.result.status,
      'winner_entry': m.winner,
      'live': _liveRound(m),
      'computed_at_seq': computedAtSeq,
      'core_version': coreVersion,
    },
];

/// Текущий (ещё не завершённый) раунд матча в игре — сколько раундов уже
/// сыграно с обеих сторон, плюс один; `null`, если матч не идёт прямо сейчас.
Map<String, Object?>? _liveRound(BracketMatch m) {
  if (m.result.status != 'in_progress') return null;
  var done = 0;
  final r1 = m.result.rounds1;
  final r2 = m.result.rounds2;
  for (var i = 0; i < r1.length; i++) {
    if (r1[i] != null && r2[i] != null) done++;
  }
  return {'round': done + 1};
}

List<Map<String, Object?>> _bracketSlotRows(
  String stageId,
  EliminationState state,
  int computedAtSeq,
  String coreVersion,
) {
  final structure = state.structure;
  final rows = <Map<String, Object?>>[];
  for (final slot in structure.slots) {
    final m = state.bySlot(slot.key);
    final kind = slot.third ? 'third' : 'main';
    final round = slot.third ? structure.rounds : slot.round;
    for (final side in const [1, 2]) {
      final entryId = side == 1 ? m.entry1 : m.entry2;
      // bracket_conflict помечает либо сторону матча ('matchId:side' — очки
      // конфликтуют со слотом), либо участника напрямую ('entry:id' — один
      // и тот же участник занял два живых слота, elimination.dart §строки
      // «Один участник не может занимать два живых слота»); слот-строка
      // отражает конфликт своего участника в любом из этих видов.
      final conflict = state.flags.any(
        (f) =>
            f.code == FlagCode.bracketConflict &&
            (f.ref == '${m.matchId}:$side' ||
                (entryId != null && f.ref == 'entry:$entryId')),
      );
      rows.add({
        'stage_id': stageId,
        'kind': kind,
        'round': round,
        // Круг r несёт size>>(r-1) входящих линий — по две на матч, по одной
        // на сторону; третье место делит нумерацию с финалом через `kind`.
        'position': 2 * slot.position - 2 + side,
        'entry_id': entryId,
        'source': _feedSource(structure.feed(slot, side)),
        'conflict': conflict,
        'computed_at_seq': computedAtSeq,
        'core_version': coreVersion,
      });
    }
  }
  return rows;
}

String _feedSource(Feed f) => switch (f) {
  SeedFeed(:final seed) => 'seed:$seed',
  WinnerFeed(:final from) => 'winner:${from.key}',
  LoserFeed(:final from) => 'loser:${from.key}',
};
