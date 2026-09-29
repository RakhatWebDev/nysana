import 'store.dart';

/// Часы движка. Логика берёт время только отсюда — тесты подменяют его.
abstract interface class Clock {
  DateTime now();
}

final class SystemClock implements Clock {
  const SystemClock();
  @override
  DateTime now() => DateTime.now().toUtc();
}

/// Часы для тестов: время двигается только вручную.
final class ManualClock implements Clock {
  ManualClock(DateTime start) : _now = start.toUtc();
  DateTime _now;

  @override
  DateTime now() => _now;

  void advance(Duration d) => _now = _now.add(d);
  set time(DateTime t) => _now = t.toUtc();
}

/// Ключ `local_meta`: поправка часов устройства к серверу, мс (§5, §7 п. 3).
const clockOffsetKey = 'clock_offset_ms';

/// Порог предупреждения о сдвиге часов устройства (§5).
const clockSkewWarning = Duration(minutes: 2);

/// Записывает поправку часов по `server_now` из ответа сервера и
/// возвращает её. Задержка сети не вычитается: точность до секунд здесь
/// достаточна, а `effective_at` всё равно ставит сервер.
Future<Duration> recordServerTime(
  SyncWriter store,
  Clock clock,
  DateTime serverNow,
) async {
  final offset = serverNow.difference(clock.now());
  await store.putMeta(clockOffsetKey, offset.inMilliseconds);
  return offset;
}

/// Текущая поправка часов (ноль, если сервер ещё не отвечал).
Future<Duration> clockOffset(SyncReader store) async => Duration(
  milliseconds: (await store.meta(clockOffsetKey) as num?)?.toInt() ?? 0,
);
