import '../events/event.dart';
import '../util/stable_sort.dart';

/// Порядок свёртки (§5.2): событие этапа k — после событий единиц,
/// видевших k-1, и до видевших k; внутри единицы — по unit_event_no;
/// между разными единицами — детерминированно по unit_id (итог от этого
/// порядка не зависит — проверяется свойствами в Task 15); при равенстве
/// всего этого — по seq (null последним), затем по event_id.
List<Event> orderEvents(Iterable<Event> events) {
  final seen = <String>{};
  final unique = <Event>[
    for (final e in events)
      if (seen.add(e.eventId)) e,
  ];
  return stableSorted(unique, _compare);
}

int _compare(Event a, Event b) {
  final ma = a.stageEventNo ?? (a.stageEventNoSeen ?? 0);
  final mb = b.stageEventNo ?? (b.stageEventNoSeen ?? 0);
  if (ma != mb) return ma.compareTo(mb);
  final ca = a.isStageEvent ? 0 : 1;
  final cb = b.isStageEvent ? 0 : 1;
  if (ca != cb) return ca.compareTo(cb);
  final ua = a.unitId ?? '';
  final ub = b.unitId ?? '';
  final u = ua.compareTo(ub);
  if (u != 0) return u;
  final n = (a.unitEventNo ?? 0).compareTo(b.unitEventNo ?? 0);
  if (n != 0) return n;
  // События без unit_event_no (уровень матча до выделения единицы) — по seq
  // сервера (null последним), затем по event_id: порядок полностью
  // определён и не зависит от порядка входа.
  final sa = a.seq;
  final sb = b.seq;
  if (sa != sb) {
    if (sa == null) return 1;
    if (sb == null) return -1;
    return sa.compareTo(sb);
  }
  return a.eventId.compareTo(b.eventId);
}
