import 'package:nysana_core/nysana_core.dart' show canonicalJson;

import 'model.dart';
import 'store.dart';

/// Первичный ключ каждой таблицы проекций (§7), кроме `proj_stage_status` —
/// она не участвует в общем дифе ниже, у неё своя, отдельная логика записи
/// (`PgStore.writeStage` всегда её upsert'ит, диф ей не нужен). Нужен, чтобы
/// сопоставить строки старой и новой свёртки этапа и решить upsert/delete.
const Map<String, List<String>> projectionPrimaryKeys = {
  'proj_unit_score': ['unit_id', 'side'],
  'proj_standing': ['stage_id', 'entry_id'],
  'proj_match': ['match_id'],
  'proj_bracket_slot': ['stage_id', 'kind', 'round', 'position'],
  'proj_final_ranking': ['competition_id', 'entry_id'],
  'proj_team_standing': ['stage_id', 'group_key'],
  'proj_protest': ['protest_event_id'],
};

/// Диф двух свёрток одного этапа (§7, задача 9): [next] — свежая свёртка
/// (`fold.foldStage`), [current] — то, что уже записано в БД (`WorkerStore.
/// currentProjections`). [tournamentId]/[cursor] передаёт вызывающий (сам
/// `foldStage` их не знает — он видит только один этап, не турнирный
/// курсор).
///
/// `proj_stage_status` не входит в общий диф по таблицам ниже: [next] несёт
/// ровно одну её строку всегда (и при успешной свёртке, и при
/// `ProjectionSet.error` — §12), её поля идут прямо в верхнеуровневые поля
/// [StageWrite] и всегда upsert'ятся заново (`PgStore.writeStage`), в том
/// числе когда флаги/ошибка не изменились — курсор в ней обязан быть
/// актуальным на каждую свёртку.
///
/// Остальные таблицы — только те, что упомянуты в [next] ([ProjectionSet.
/// has]: ключа нет — эта свёртка таблицу не ведёт, диф её не трогает, даже
/// если в [current] для неё есть строки; ключ есть, список пуст — строк
/// больше нет, диф удаляет всё, что было записано раньше — решение
/// контролёра после ревью задач 7–8, см. `task-9-brief.md`). Внутри
/// упомянутой таблицы: строка, которой нет по ключу в [current], и строка,
/// чьи поля — **кроме** `computed_at_seq`/`core_version` — отличаются от
/// старой (канонический jsonb — `canonicalJson`, глобальное ограничение по
/// детерминизму) — upsert (новую строку целиком, метаданные включая); ключ,
/// оставшийся в [current], но не встретившийся в [next] — delete.
///
/// `computed_at_seq`/`core_version` нарочно исключены из сравнения (ревью
/// задачи 9, fix round 1): их несёт вся свёртка этапа целиком (§7 — одно и то
/// же значение на каждой строке одного прохода `foldStage`), так что при
/// живом рефолде они меняются почти всегда, даже когда содержимое конкретной
/// строки — нет; сравнивая их наравне с остальными полями, диф считал бы
/// changed вообще всё на каждый проход, и «неизменная строка не пишется»
/// никогда бы не выполнялось на практике. Раз метаданные не сравниваются и
/// не пишутся, когда больше ничего в строке не изменилось, старое значение
/// `computed_at_seq` в БД так и остаётся — то есть для строки, которую
/// [diffStage] не тронул, оно означает не «на этом проходе», а «на seq, когда
/// эта строка в последний раз реально менялась». `proj_stage_status`
/// исключена из этого правила — у неё это разрешено отдельно, см. выше.
StageWrite diffStage(
  ProjectionSet next,
  ProjectionSet current, {
  required String tournamentId,
  required Cursor cursor,
}) {
  final statusRows = next['proj_stage_status'];
  if (statusRows.length != 1) {
    throw ArgumentError(
      'diffStage: next must carry exactly one proj_stage_status row, got '
      '${statusRows.length}',
    );
  }
  final status = statusRows.single;

  final upserts = <String, List<Map<String, Object?>>>{};
  final deletes = <String, List<Map<String, Object?>>>{};
  for (final table in next.tables.keys) {
    if (table == 'proj_stage_status') continue;
    final pk = projectionPrimaryKeys[table];
    if (pk == null) {
      throw ArgumentError('diffStage: unknown projection table "$table"');
    }

    final currentByKey = {
      for (final row in current[table]) _keyOf(row, pk): row,
    };
    final nextKeys = <String>{};
    final changed = <Map<String, Object?>>[];
    for (final row in next[table]) {
      final key = _keyOf(row, pk);
      nextKeys.add(key);
      final prev = currentByKey[key];
      if (prev == null ||
          canonicalJson(_withoutFoldMetadata(prev)) !=
              canonicalJson(_withoutFoldMetadata(row))) {
        changed.add(row);
      }
    }
    if (changed.isNotEmpty) upserts[table] = changed;

    final gone = [
      for (final entry in currentByKey.entries)
        if (!nextKeys.contains(entry.key))
          {for (final c in pk) c: entry.value[c]},
    ];
    if (gone.isNotEmpty) deletes[table] = gone;
  }

  return StageWrite(
    stageId: status['stage_id']! as String,
    tournamentId: tournamentId,
    cursor: cursor,
    computedAtSeq: status['computed_at_seq']! as int,
    computedAtStageEventNo: status['computed_at_stage_event_no']! as int,
    coreVersion: status['core_version']! as String,
    flags: [for (final f in status['flags']! as List<Object?>) f! as String],
    error: status['error'] as String?,
    upserts: upserts,
    deletes: deletes,
  );
}

/// Ключ строки по колонкам [pk], как канонический JSON её значений в порядке
/// [pk] — устойчив к типу значения (строка/число), в отличие от `toString()`.
String _keyOf(Map<String, Object?> row, List<String> pk) =>
    canonicalJson([for (final c in pk) row[c]]);

/// Колонки, которые несёт вся свёртка этапа целиком, а не конкретная строка
/// (§7) — исключены из сравнения строк в [diffStage] (fix round 1): иначе
/// диф считал бы каждую строку изменившейся при каждом рефолде, даже когда её
/// собственные поля не тронуты.
const _foldMetadataColumns = {'computed_at_seq', 'core_version'};

Map<String, Object?> _withoutFoldMetadata(Map<String, Object?> row) => {
  for (final entry in row.entries)
    if (!_foldMetadataColumns.contains(entry.key)) entry.key: entry.value,
};
