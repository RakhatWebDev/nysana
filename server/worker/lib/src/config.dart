/// `platform_setting('schema_version')`, под которую собран этот воркер (§3):
/// другое значение в БД — выход с кодом 2.
const String expectedSchemaVersion = '4.34';

/// Ошибка конфигурации воркера: переменная окружения [variable] отсутствует
/// или не может быть разобрана; [reason], если задан, уточняет, почему.
final class ConfigError extends Error {
  ConfigError(this.variable, [this.reason]);

  final String variable;
  final String? reason;

  @override
  String toString() => reason == null
      ? 'ConfigError: $variable'
      : 'ConfigError: $variable ($reason)';
}

/// Конфигурация процесса воркера (§2 доп. подпроекта 3): читается из
/// переменных окружения один раз при старте.
final class WorkerConfig {
  const WorkerConfig({
    required this.dbUrl,
    required this.holder,
    required this.httpPort,
    required this.pollMs,
    required this.recomputeBudgetMs,
    required this.selfCheckEvery,
  });

  /// `NYSANA_DB_URL` — прямое подключение к Postgres, порт 5432, без пулера.
  /// Обязательна: без неё [ConfigError] с именем этой переменной.
  final String dbUrl;

  /// `NYSANA_WORKER_HOLDER` — метка процесса, пишется в `worker_lease.holder`.
  final String holder;

  /// `NYSANA_HTTP_PORT` — порт `/health`, `/metrics`.
  final int httpPort;

  /// `NYSANA_POLL_MS` — период опроса блокировки/событий, миллисекунды.
  final int pollMs;

  /// `NYSANA_RECOMPUTE_BUDGET_MS` — бюджет на шаг очереди пересчёта за один
  /// проход цикла, миллисекунды.
  final int recomputeBudgetMs;

  /// `NYSANA_SELF_CHECK_EVERY` — самопроверка раз в столько проходов цикла.
  final int selfCheckEvery;

  static const int _defaultHttpPort = 8080;
  static const int _defaultPollMs = 1000;
  static const int _defaultRecomputeBudgetMs = 200;
  static const int _defaultSelfCheckEvery = 500;
  static const String _defaultHolder = 'worker';

  /// Собирает конфигурацию из [env]. Бросает [ConfigError] на отсутствующий
  /// `NYSANA_DB_URL` или на нечисловое значение числовой переменной.
  factory WorkerConfig.fromEnv(Map<String, String> env) {
    final dbUrl = env['NYSANA_DB_URL'];
    if (dbUrl == null || dbUrl.isEmpty) {
      throw ConfigError('NYSANA_DB_URL');
    }
    return WorkerConfig(
      dbUrl: dbUrl,
      holder: _string(env, 'NYSANA_WORKER_HOLDER', _defaultHolder),
      httpPort: _int(env, 'NYSANA_HTTP_PORT', _defaultHttpPort),
      pollMs: _int(env, 'NYSANA_POLL_MS', _defaultPollMs),
      recomputeBudgetMs: _int(
        env,
        'NYSANA_RECOMPUTE_BUDGET_MS',
        _defaultRecomputeBudgetMs,
      ),
      selfCheckEvery: _int(
        env,
        'NYSANA_SELF_CHECK_EVERY',
        _defaultSelfCheckEvery,
      ),
    );
  }

  static String _string(Map<String, String> env, String name, String fallback) {
    final raw = env[name];
    return raw == null || raw.isEmpty ? fallback : raw;
  }

  static int _int(Map<String, String> env, String name, int fallback) {
    final raw = env[name];
    if (raw == null) return fallback;
    final value = int.tryParse(raw);
    if (value == null) throw ConfigError(name, 'not an integer: $raw');
    return value;
  }
}
