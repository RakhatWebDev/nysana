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
/// чьи поля отличаются от старой (канонический jsonb — `canonicalJson`,
/// глобальное ограничение по детерминизму) — upsert; ключ, оставшийся в
/// [current], но не встретившийся в [next] — delete; байт-в-байт совпавшая
/// строка не попадает никуда.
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
      if (prev == null || canonicalJson(prev) != canonicalJson(row)) {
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
