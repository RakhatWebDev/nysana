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
