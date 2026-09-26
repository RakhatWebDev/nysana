import 'model.dart';
import 'store.dart';

/// `proj_protest` строки грязного этапа (§7 доп. подпроекта 3, задача 13) из
/// "сырых" [ProtestCase] (`WorkerStore.protestsOfStage`): по одной строке на
/// протест, ключ — `protest_event_id` (`protest_case.filed_event_id`,
/// «событие подачи»). `status`/`deadline`/`unit_id` — прямое зеркало (§7:
/// «зеркало `protest_case`… только для экранов»); `signatures` — последняя
/// действующая `protest.decision_signed` каждого `author_person_id`
/// (`unit_event_no` максимальный — та же формула, что `nysana_private.
/// protest_tally` уже применила в БД, чтобы решить статус, который здесь
/// просто зеркалится; воркер её не пересчитывает заново, только строит список
/// для экрана), список канонически отсортирован по `person_id` —
/// детерминизм записи (глобальное ограничение: одинаковые события →
/// байт-в-байт одинаковые строки), поскольку ни порядок `event_log`, ни
/// порядок join'а в БД сам по себе не гарантирован. `appeal_status` — `null`
/// (апелляции вне v1 этого подпроекта, §7). `computed_at_seq`/[coreVersion] —
/// те же значения, что несёт вся остальная свёртка этого прохода этапа (§7:
/// «все строки несут `computed_at_seq`… и `core_version`») — `proj_protest`
/// не сворачивается ядром отдельно от них, так что не может опираться на
/// собственный подсчёт.
List<Map<String, Object?>> protestRowsOf(
  List<ProtestCase> cases, {
  required int computedAtSeq,
  required String coreVersion,
}) => [
  for (final c in cases)
    {
      'protest_event_id': c.filedEventId,
      'unit_id': c.unitId,
      'status': c.status,
      'deadline': c.deadline?.toUtc().toIso8601String(),
      'signatures': _latestSignatures(c.signatures),
      'appeal_status': null,
      'computed_at_seq': computedAtSeq,
      'core_version': coreVersion,
    },
];

/// Последняя подпись каждого `author_person_id` среди [events]
/// (`protest.decision_signed`, только `admitted` — §5.2 п.4: только
/// действующие события сворачиваются), по `unit_event_no` (та же мера, что
/// `nysana_private.protest_tally` использует для «последней подписи» в БД);
/// канонически отсортирован по `person_id`, не по порядку прихода — §4
/// доп. подпроекта 3 / глобальное ограничение по детерминизму.
List<Map<String, Object?>> _latestSignatures(List<StoredEvent> events) {
  final latest = <String, StoredEvent>{};
  for (final e in events) {
    if (!e.admitted) continue;
    final prev = latest[e.authorPersonId];
    if (prev == null || _laterThan(e, prev)) latest[e.authorPersonId] = e;
  }
  final rows = [
    for (final e in latest.values)
      {
        'person_id': e.authorPersonId,
        'outcome': e.payload['outcome'],
        'event_id': e.eventId,
      },
  ];
  rows.sort(
    (a, b) => (a['person_id']! as String).compareTo(b['person_id']! as String),
  );
  return rows;
}

/// [a] — более поздняя подпись того же человека, чем [b] (§2.5 доп.
/// подпроекта 2 / `nysana_private.protest_tally`: `unit_event_no` больше —
/// событие позже в потоке этого протеста; `unitEventNo` — `null` для события,
/// которое ещё не прошло приём, но `admittedEventsOfStage`/`admitted` уже
/// отфильтровали такие раньше, чем этот код их увидит).
bool _laterThan(StoredEvent a, StoredEvent b) =>
    (a.unitEventNo ?? 0) > (b.unitEventNo ?? 0);
