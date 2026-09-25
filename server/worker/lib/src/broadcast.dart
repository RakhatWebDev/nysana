import 'store.dart';

/// Форматы сообщений в каналы Realtime воркера (§8, §3.8 доп.): только
/// сборка payload'а — само решение «когда» (публичный канал — только для
/// турнира `public`; служебный — всегда, включая упавшую свёртку) требует
/// знать видимость турнира, а этот модуль её не читает; его принимает
/// `PgStore.writeStage`, которая одна знает и БД, и транзакцию, в которой
/// `realtime.send` должен уйти (§4: сообщение — только при коммите).

/// Служебный канал `t:{tid}:staff` (§8): без значений — только флаги и факт
/// ошибки (`error: bool`), не сам текст исключения. Отправляется всегда,
/// независимо от видимости турнира.
ChannelMessage staffProjectionMessage(StageWrite w) => ChannelMessage(
  channel: 't:${w.tournamentId}:staff',
  payload: {
    'kind': 'projection',
    'stage_id': w.stageId,
    'computed_at_seq': w.computedAtSeq,
    'flags': w.flags,
    'error': w.error != null,
  },
);

/// Публичный канал `t:{tid}:public` (§8): тоже без значений — только что
/// изменилось и по какой `computed_at_seq`, клиент перечитывает снимок через
/// REST. [tables] — таблицы, которые эта запись действительно тронула
/// (объединение [StageWrite.upserts]/[StageWrite.deletes] по ключам),
/// отсортированы для детерминизма сообщения. Отправляется только турнирам
/// `public` — это условие проверяет вызывающий, не этот модуль.
ChannelMessage publicProjectionMessage(StageWrite w, Iterable<String> tables) =>
    ChannelMessage(
      channel: 't:${w.tournamentId}:public',
      payload: {
        'kind': 'projection',
        'stage_id': w.stageId,
        'tables': [...tables]..sort(),
        'computed_at_seq': w.computedAtSeq,
      },
    );
