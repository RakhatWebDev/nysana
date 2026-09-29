import 'model.dart';

/// Чтение локального хранилища движка (§2 `store`).
abstract interface class SyncReader {
  /// Записи очереди в порядке `client_seq`. Фильтры складываются по «и».
  Future<List<OutboxEntry>> outbox({
    String? tournamentId,
    String? authorUserId,
    SendState? state,
    int? limit,
  });

  Future<OutboxEntry?> outboxEntry(String eventId);

  /// Номер, который получит следующая запись очереди (с 1).
  Future<int> nextClientSeq();

  /// Курсор `events_since` этого пользователя (§4): видимость сервера
  /// зависит от области автора запроса, поэтому курсор ведётся по
  /// (турнир, пользователь) — общий на турнир курсор скрыл бы от одного
  /// автора события, мимо которых уже пробежал курсор другого (C2).
  Future<SyncCursor> cursor(String tournamentId, String userId);

  /// События этапа из `local_events` в порядке курсора.
  Future<List<ServerEvent>> eventsOfStage(String tournamentId, String stageId);

  Future<ServerEvent?> event(String eventId);

  /// Снимок области турнира (§4, `local_scope`), `null` — не загружен.
  Future<Map<String, Object?>?> scope(String tournamentId);

  /// Значение `local_meta` (JSON), `null` — нет.
  Future<Object?> meta(String key);

  /// Сохранённые сессии общего планшета, старые первыми.
  Future<List<SavedSession>> sessions();
}

/// Запись. Каждый метод атомарен сам по себе; несколько — через
/// [SyncStore.transaction].
abstract interface class SyncWriter implements SyncReader {
  /// Ставит событие в очередь (§3 п. 1): выдаёт `client_seq` и увеличивает
  /// счётчик в той же транзакции, что и вставка. Из [envelope] берутся
  /// `event_id`, `tournament_id`, `author_user_id`, `lease_id`; в конверт
  /// записывается выданный `client_seq`. [authorPersonId] хранится рядом с
  /// конвертом для локальной свёртки.
  Future<OutboxEntry> appendOutbox(
    Map<String, Object?> envelope, {
    String? authorPersonId,
  });

  /// `pending → sent` для перечисленных; прочие не трогает.
  Future<void> markSent(Iterable<String> eventIds);

  /// Записывает серверный статус и `acked` — ровно один раз: для уже
  /// подтверждённой или неизвестной записи ничего не меняет и отвечает `false`.
  Future<bool> ack(String eventId, ServerStatus status);

  /// `sent → pending`: для перечисленных или, без списка, для всех (после
  /// падения процесса, §3 п. 2). Возвращает число сброшенных.
  Future<int> resetSent([Iterable<String>? eventIds]);

  /// Кладёт страницу `events_since` в `local_events` и двигает курсор
  /// [userId] — одной транзакцией. Курсор назад не двигается ([StateError]).
  /// События — в общую для устройства `local_events` (видимые другому
  /// автору того же устройства события пока также остаются видимы ему —
  /// известный минус, не в этом раунде правок).
  Future<void> putEvents(
    String tournamentId,
    String userId,
    List<ServerEvent> events,
    SyncCursor cursor,
  );

  /// Возвращает курсор [userId] в турнире к началу (§4): область автора
  /// расширилась, и события новой части области, лежащие позади курсора,
  /// нужно дотянуть. Повторное получение идемпотентно (`local_events` — по
  /// `event_id`).
  Future<void> resetCursor(String tournamentId, String userId);

  Future<void> putScope(String tournamentId, Map<String, Object?> scope);

  /// `null` удаляет ключ.
  Future<void> putMeta(String key, Object? value);

  Future<void> putSession(SavedSession session);

  Future<void> removeSession(String userId);

  /// Стирает очередь и сохранённую сессию автора (§6: отзыв устройства
  /// автора после досылки или по истечении срока).
  Future<void> purgeAuthor(String authorUserId);

  /// Стирает все локальные данные (§6, отзыв устройства).
  Future<void> wipe();
}

/// Хранилище движка. Реализации: [MemoryStore] (тесты) и `DriftStore`.
abstract interface class SyncStore implements SyncWriter {
  /// Выполняет [body] атомарно: при исключении не применяется ничего.
  /// Транзакции выполняются по одной, поэтому внутри [body] — только
  /// переданный `tx`: вызов самого хранилища ждал бы конца этой же
  /// транзакции.
  Future<T> transaction<T>(Future<T> Function(SyncWriter tx) body);

  Future<void> close();
}
