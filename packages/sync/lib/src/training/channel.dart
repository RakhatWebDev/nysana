import 'dart:math';

import '../clock.dart';
import '../transport.dart';
import 'model.dart';
import 'store.dart';
import 'transport.dart';

/// Итог одного [TrainingChannel.sync].
final class TrainingSyncReport {
  /// Строки, принятые сервером в этом проходе.
  int pushed = 0;

  /// Строки, которые сервер отклонил: `(таблица, ключ, причина)`.
  final List<(TrainingTable, String, String)> rejected = [];

  /// Строки, полученные с сервера.
  int pulled = 0;

  /// Сеть или сервер недоступны: всё осталось на телефоне, повтор позже.
  bool offline = false;

  /// Сессия владельца истекла — нужен вход; данные на телефоне целы.
  bool needsLogin = false;

  /// У вошедшего ещё нет профиля ([TrainingNeedsProfile]).
  bool needsProfile = false;

  /// Неожиданный сбой прохода: данные на телефоне, повтор — как без связи
  /// ([offline] тоже стоит).
  (Object, StackTrace)? error;
}

/// Лёгкий канал синхронизации дневника тренировок (T14, спецификация
/// платформы §5.3 п. 2). В отличие от событий турнира здесь нет журнала,
/// аренды и подписей: дневник личный, пишет его один человек со своих
/// телефонов. Телефон хранит строки целиком ([TrainingStore]), правка
/// помечает строку «не отправлена»; [sync] отправляет такие строки пачками
/// (`training_push`), затем забирает изменения по курсору
/// (`training_pull`). Кто новее — решают часы телефона с поправкой к
/// серверу (`client_updated_at`), одинаково на сервере и здесь
/// ([mergeTrainingRow]).
///
/// Из движка турнира взяты часы ([Clock]), поправка по `server_now`, ошибки
/// транспорта ([TransportUnavailable], [SessionExpired]) и задержка
/// повторов (0,5 с, вдвое, не больше 30 с).
final class TrainingChannel {
  TrainingChannel({
    required this.ownerId,
    required TrainingStore store,
    required TrainingTransport transport,
    Clock clock = const SystemClock(),
  }) : _store = store,
       _transport = transport,
       _clock = clock;

  static const pushBatch = 500;
  static const pullPage = 500;
  static const minDelay = Duration(milliseconds: 500);
  static const maxDelay = Duration(seconds: 30);

  final String ownerId;
  final TrainingStore _store;
  final TrainingTransport _transport;
  final Clock _clock;

  int _failures = 0;
  DateTime? _notBefore;

  /// Раньше этого времени [sync] на сервер не ходит (задержка повтора).
  DateTime? get notBefore => _notBefore;

  /// Время для `client_updated_at`: часы телефона с поправкой к серверу.
  Future<DateTime> now() async =>
      _clock.now().add(await _store.clockOffset(ownerId));

  /// Записывает правку на телефоне: [data] — колонки строки без
  /// `client_updated_at` (его ставит канал). Сеть не нужна.
  Future<TrainingRow> save(
    TrainingTable table,
    Map<String, Object?> data,
  ) async => _store.writeLocal(
    ownerId,
    TrainingRow(
      table: table,
      data: {...data, 'client_updated_at': _iso(await now())},
      dirty: true,
    ),
  );

  /// Удаляет строку пометкой (она должна дойти до других телефонов).
  /// Нет такой строки — ничего не делает и отвечает `null`.
  Future<TrainingRow?> delete(TrainingTable table, String key) async {
    final current = await _store.row(ownerId, table, key);
    if (current == null) return null;
    final at = _iso(await now());
    return _store.writeLocal(
      ownerId,
      current.copyWith(
        data: {...current.data, 'deleted_at': at, 'client_updated_at': at},
      ),
    );
  }

  /// Отправка и получение. Не бросает: сбои — в отчёте и в задержке
  /// следующей попытки. [now] — не ждать этой задержки (человек вернулся в
  /// приложение или нажал «Повторить»).
  Future<TrainingSyncReport> sync({bool now = false}) async {
    final report = TrainingSyncReport();
    final wait = now ? null : _notBefore;
    if (wait != null && _clock.now().isBefore(wait)) {
      report.offline = true;
      return report;
    }
    try {
      await _push(report);
      await _pull(report);
      _failures = 0;
      _notBefore = null;
    } on SessionExpired {
      report.needsLogin = true;
    } on TrainingNeedsProfile {
      report.needsProfile = true;
    } on TransportUnavailable {
      _backOff(report);
    } catch (e, st) {
      // Сервер ответил ошибкой, которой мы не ждали: без повтора записи
      // остались бы на телефоне до следующей правки.
      report.error = (e, st);
      _backOff(report);
    }
    return report;
  }

  void _backOff(TrainingSyncReport report) {
    report.offline = true;
    // Дальше задержка всё равно упирается в [maxDelay].
    final delay = minDelay * pow(2, min(_failures, 10)).toInt();
    _failures++;
    _notBefore = _clock.now().add(delay > maxDelay ? maxDelay : delay);
  }

  Future<void> _push(TrainingSyncReport report) async {
    while (true) {
      final batch = await _store.dirty(ownerId, limit: pushBatch);
      if (batch.isEmpty) return;
      final changes = <String, List<Map<String, Object?>>>{};
      for (final r in batch) {
        (changes[r.table.wire] ??= []).add({
          for (final e in r.data.entries)
            if (!trainingServerFields.contains(e.key)) e.key: e.value,
        });
      }
      final res = await _transport.push(ownerId, changes);
      await _serverTime(res);
      final rejected = <(TrainingTable, String), String>{};
      for (final x in (res['rejected'] as List? ?? const [])) {
        final m = (x as Map).cast<String, Object?>();
        final key = m['id'] as String?;
        final table = TrainingTable.tryWire(m['table']! as String);
        // Отказ по таблице, которой этот клиент не знает, — не его строка.
        if (key == null || table == null) continue;
        final reason = m['reason']! as String;
        rejected[(table, key)] = reason;
        report.rejected.add((table, key, reason));
      }
      // Строку без ключа сервер отклоняет без ключа: телефон таких не
      // создаёт ([TrainingRow] требует ключ), так что каждая отправленная
      // строка либо принята, либо в [rejected].
      await _store.settle(ownerId, batch, rejected);
      report.pushed += batch.length - rejected.length;
    }
  }

  Future<void> _pull(TrainingSyncReport report) async {
    final stored = await _store.cursor(ownerId);
    // Клиент узнал новые таблицы: их строки прошлая версия пропускала, а
    // курсор ушёл дальше — один раз получаем всё с начала (слияние строк
    // повтор выдерживает).
    var after = await _store.tablesSeen(ownerId) == trainingTablesTag
        ? stored
        : 0;
    while (true) {
      final res = await _transport.pull(ownerId, after, pullPage);
      await _serverTime(res);
      final rows = <TrainingRow>[];
      for (final x in res['rows']! as List) {
        // Таблица новее приложения: строку пропускаем; её получит версия,
        // которая таблицу знает (метка выше).
        final table = TrainingTable.tryWire((x as Map)['table']! as String);
        if (table == null) continue;
        rows.add(
          TrainingRow(
            table: table,
            data: (x['row']! as Map).cast<String, Object?>(),
          ),
        );
      }
      after = (res['cursor']! as num).toInt();
      await _store.applyRemote(ownerId, rows, after > stored ? after : stored);
      report.pulled += rows.length;
      if (res['more'] != true) break;
    }
    await _store.putTablesSeen(ownerId, trainingTablesTag);
  }

  Future<void> _serverTime(Map<String, Object?> res) async {
    final s = res['server_now'];
    if (s is String) {
      await _store.putClockOffset(
        ownerId,
        DateTime.parse(s).toUtc().difference(_clock.now()),
      );
    }
  }

  static String _iso(DateTime t) => t.toUtc().toIso8601String();
}
