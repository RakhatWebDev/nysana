import 'model.dart';
import 'store.dart';
import 'transport.dart';

/// Ключ `local_meta`: после полученного `stage.started` снимок области
/// турнира нужно перечитать; снимается только после успешного
/// перечитывания.
String scopeStaleKey(String tournamentId) => 'scope_stale:$tournamentId';

/// Итог одного [Receiver.pull].
final class PullReport {
  /// Этапы, по которым пришли события: их локальная свёртка устарела.
  final Set<String> stages = {};

  /// Полученные события в порядке курсора.
  final List<ServerEvent> events = [];

  /// Сеть недоступна или сессия истекла: догонять позже.
  bool failed = false;

  /// Сессия [Receiver.pull] истекла и не обновилась — нужен вход.
  bool needsLogin = false;
}

/// Получение (§4): курсор `(eff_tx, eff_seq, own_seq)`, страницы до 1000,
/// маркер без данных двигает только курсор. Страница и курсор записываются
/// одной транзакцией — после падения клиент продолжает с последней целой
/// страницы. Своё событие связывается с записью очереди по `event_id`
/// (локальная свёртка берёт его из `local_events`, а не из очереди).
///
/// Когда тянуть — решает движок: по сигналу канала и по таймеру.
final class Receiver {
  Receiver(this._store, this._transport, {this.pageSize = 1000});

  final SyncStore _store;
  final SyncTransport _transport;
  final int pageSize;

  /// Догоняет журнал турнира от имени [userId] до пустой страницы.
  Future<PullReport> pull(String userId, String tournamentId) async {
    final report = PullReport();
    var refreshed = false;
    while (true) {
      final after = await _store.cursor(tournamentId, userId);
      final EventsPage page;
      try {
        page = await _transport.eventsSince(
          userId,
          tournamentId,
          after,
          limit: pageSize,
        );
      } on SessionExpired {
        if (!refreshed && await _refresh(userId)) {
          refreshed = true;
          continue;
        }
        report
          ..failed = true
          ..needsLogin = true;
        return report;
      } on TransportUnavailable {
        report.failed = true;
        return report;
      }
      final last = page.last;
      if (last == null) return report;
      if (!(last > after)) {
        throw StateError('events_since did not advance: $after → $last');
      }
      final started = page.events.any((e) => e.type == 'stage.started');
      await _store.transaction((tx) async {
        await tx.putEvents(tournamentId, userId, page.events, last);
        // Снимок области устарел (§4): отметка — той же транзакцией, что и
        // страница, чтобы сбой после записи страницы (например, на
        // последней пустой) не потерял повод перечитать снимок (I3).
        if (started) await tx.putMeta(scopeStaleKey(tournamentId), true);
      });
      report.events.addAll(page.events);
      report.stages.addAll(page.events.map((e) => e.stageId));
    }
  }

  Future<bool> _refresh(String userId) async {
    try {
      return await _transport.refreshSession(userId);
    } on TransportUnavailable {
      return false;
    }
  }

  /// Нужно ли тянуть по сигналу канала (§4): события, аренда, назначения.
  static bool wakesUp(StaffSignal s) =>
      s.kind == 'event' || s.kind == 'lease' || s.kind == 'assignment';
}
