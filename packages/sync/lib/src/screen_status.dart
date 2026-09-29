import 'package:nysana_core/nysana_core.dart' as core;

import 'local_state.dart';
import 'model.dart';

/// Статусы на экране судьи (§9).
enum ScreenStatus {
  /// В очереди, ответа сервера ещё нет.
  notSent,

  /// Принято, но проекция сервера ещё не совпала с локальной свёрткой.
  unofficial,

  /// Проекция сервера совпала с локальной свёрткой.
  serverConfirmed,

  /// Этап опубликован.
  published,

  /// Карантин: решает главный судья.
  quarantined,

  /// Отклонено сервером (причина — в статусе события).
  rejected,

  /// `duplicate_mismatch`: номер события занят другим — красная плашка.
  conflict,

  /// Флаги `score_conflict` / `invalid_value` по единице.
  needsHeadJudge,

  /// Сервер посчитал всё, что есть у клиента, и получил другое: на экране —
  /// серверное, в телеметрию — отчёт.
  diverged,
}

/// Строка `proj_unit_score` сервера.
final class ServerUnitScore {
  const ServerUnitScore({
    required this.unitId,
    required this.side,
    required this.arrows,
    required this.total,
    required this.flags,
    required this.computedAtSeq,
  });

  final String unitId;
  final int side;
  final List<Object?>? arrows;
  final int? total;
  final List<Object?> flags;
  final int computedAtSeq;

  static ServerUnitScore fromRow(Map<String, Object?> r) => ServerUnitScore(
    unitId: r['unit_id']! as String,
    side: (r['side']! as num).toInt(),
    arrows: r['arrows'] as List?,
    total: (r['total'] as num?)?.toInt(),
    flags: (r['flags'] as List?) ?? const [],
    computedAtSeq: (r['computed_at_seq']! as num).toInt(),
  );
}

const _headJudgeFlags = {
  core.FlagCode.scoreConflict,
  core.FlagCode.invalidValue,
};

/// Статус единицы [unitKey] (ключ ядра) и стороны [side] по локальной
/// свёртке [stage] и проекции сервера [server] (§9).
ScreenStatus unitStatus(
  LocalStage stage,
  String unitKey, {
  int side = 1,
  ServerUnitScore? server,
}) {
  final local = stage.unitScores
      .where((u) => u.unitKey == unitKey && u.side == side)
      .firstOrNull;
  final mine = stage.localUnitKeys[unitKey] ?? const {};
  if (mine.any(stage.unsentEventIds.contains)) return ScreenStatus.notSent;
  if (local != null &&
      local.flags.any((f) => _headJudgeFlags.contains(f['code']))) {
    return ScreenStatus.needsHeadJudge;
  }
  if (stage.published) return ScreenStatus.published;
  if (server == null || local == null) return ScreenStatus.unofficial;
  if (_same(local, server)) return ScreenStatus.serverConfirmed;
  // Сервер посчитал всё, что клиент получил по этой единице, и своих
  // неподтверждённых нет — расхождение настоящее.
  final seen = stage.unitSeq[unitKey] ?? 0;
  if (mine.isEmpty && server.computedAtSeq >= seen) {
    return ScreenStatus.diverged;
  }
  return ScreenStatus.unofficial;
}

/// Статус события своей очереди (§9). [unit] — статус его единицы, если
/// событие принято и единица известна.
ScreenStatus eventStatus(OutboxEntry entry, {ScreenStatus? unit}) {
  final s = entry.serverStatus;
  if (entry.sendState != SendState.acked || s == null) {
    return ScreenStatus.notSent;
  }
  return switch (s.status) {
    IngestStatus.rejected => ScreenStatus.rejected,
    IngestStatus.duplicateMismatch => ScreenStatus.conflict,
    IngestStatus.quarantined when s.quarantineOutcome != 'accept' =>
      ScreenStatus.quarantined,
    _ => unit ?? ScreenStatus.unofficial,
  };
}

bool _same(core.UnitScore local, ServerUnitScore server) =>
    core.canonicalJson({
      'arrows': local.arrows,
      'total': local.total,
      'flags': local.flags,
    }) ==
    core.canonicalJson({
      'arrows': server.arrows,
      'total': server.total,
      'flags': server.flags,
    });
