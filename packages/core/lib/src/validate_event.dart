import 'events/catalog.dart';
import 'events/event.dart';
import 'scoring/ledger.dart';
import 'scoring/score_value.dart';
import 'scoring/subject.dart';

sealed class EventCheck {
  const EventCheck();
}

final class EventOk extends EventCheck {
  const EventOk();
}

final class EventInvalid extends EventCheck {
  final List<String> reasons;
  const EventInvalid(this.reasons);
}

/// Типы, которые может писать роль nysana_import (§2.2).
///
/// `match.completed` — подпроект 5 (§7.5): матч, решённый счётом или
/// перестрелкой, без действующего `match.completed` несёт флаг
/// `match_completion_missing`, а окно протеста сетки (якорь
/// `match_completed`) без него не открывается и не истекает — перенесённые
/// матчи иначе остались бы «неподтверждёнными» с вечно открытым окном.
/// Время события — время старой системы (`client_recorded_at`), так что
/// окна импортированных матчей уже истекли.
///
/// `entry.status_changed` — подпроект 5 (ответ владельца 5c): несостоявшийся
/// финал выражается как `dns` обоих финалистов на этапе сетки (финал
/// становится `void`: 1-е место не присуждается, финалисты делят 2-е, бой за
/// 3-е даёт 4-е и 5-е). Импорт шлёт его только в этом случае и только со
/// статусом `dns`; квалификационный статус и сумма участника не меняются.
const Set<String> legacyImportTypes = {
  'entry.status_changed',
  'score.entered',
  'score.submitted',
  'confirmation.recorded',
  'match.completed',
  'tie.resolved',
  'stage.started',
  'match.legacy_result',
  'protest.filed',
  'protest.legacy_decided',
  'stage.legacy_certified',
};

/// Проверка без БД: схема, срез v1, правила импорта, бумажный ввод,
/// значение стрел. Права и аренду проверяет триггер приёма.
EventCheck validateEvent(Event e, {ValueValidator? values}) {
  final reasons = [...validatePayload(e.type, e.payload)];
  final spec = eventCatalog[e.type];
  if (spec != null) {
    if (!spec.enabledInV1) reasons.add('not_enabled_in_v1');
    if (spec.legacyOnly && e.source != 'legacy_import') {
      reasons.add('legacy_only');
    }
  }
  if (e.source == 'legacy_import') {
    if (!legacyImportTypes.contains(e.type)) {
      reasons.add('not_allowed_for_legacy_import');
    } else if (e.type == 'tie.resolved' && reasons.isEmpty) {
      final groups = (e.payload['groups']! as List)
          .cast<Map<String, Object?>>();
      if (groups.any((g) => g['method'] == 'draw')) {
        reasons.add('draw_not_allowed_for_legacy_import');
      }
    }
  }
  // Цель (тот же этап и та же единица) проверяет триггер приёма (§2.9);
  // здесь — только наличие ссылки.
  final supersedes = e.type == 'score.corrected' || e.type == 'score.voided';
  if (supersedes && e.supersedesEventId == null) {
    reasons.add('supersedes_required');
  }
  if (!supersedes && e.supersedesEventId != null) {
    reasons.add('supersedes_not_allowed');
  }
  if (e.source == 'paper' && e.onBehalfOfPersonId == null) {
    reasons.add('paper_requires_on_behalf_of');
  }
  if (e.source == 'paper' && !e.payload.containsKey('reason_code')) {
    reasons.add('paper_requires_reason');
  }
  if (e.onBehalfOfPersonId != null && e.source != 'paper') {
    reasons.add('on_behalf_requires_paper');
  }
  if (reasons.isEmpty && values != null && e.type == 'score.entered') {
    final r = values(
      parseSubject(e.payload['subject']! as Map<String, Object?>),
      parseValue(e.payload['value']! as Map<String, Object?>),
    );
    if (r != null) reasons.add(r);
  }
  return reasons.isEmpty ? const EventOk() : EventInvalid(reasons);
}
