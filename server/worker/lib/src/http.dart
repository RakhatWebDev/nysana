import 'dart:convert';
import 'dart:io';

import 'store.dart';

/// Роль процесса для `/health` (§11): `active` держит аренду, `standby`
/// ждёт блокировку.
enum WorkerRole { active, standby }

/// Гистограмма длительности свёртки этапа (`fold_ms`, §11) в формате
/// Prometheus: накопительные корзины по верхним границам [bounds] плюс
/// `+Inf`, сумма и число наблюдений.
final class FoldHistogram {
  FoldHistogram({
    this.bounds = const [1, 5, 10, 25, 50, 100, 250, 500, 1000, 2500, 5000],
  }) : _counts = List.filled(bounds.length, 0);

  /// Верхние границы корзин, миллисекунды, по возрастанию.
  final List<num> bounds;
  final List<int> _counts;
  int _count = 0;
  double _sumMs = 0;

  void observe(Duration d) {
    final ms = d.inMicroseconds / 1000;
    for (var i = 0; i < bounds.length; i++) {
      if (ms <= bounds[i]) _counts[i]++;
    }
    _count++;
    _sumMs += ms;
  }

  int get count => _count;
  double get sumMs => _sumMs;

  /// Накопительное число наблюдений `<= bounds[i]`.
  int bucket(int i) => _counts[i];
}

/// Состояние процесса, которое `main` меняет по ходу жизни, а `/health`/
/// `/metrics` читают: роль, эпоха аренды, гистограмма свёрток.
final class WorkerStatus {
  WorkerRole role = WorkerRole.standby;

  /// Эпоха аренды; `null` в `standby`.
  int? epoch;

  final FoldHistogram foldMs = FoldHistogram();
}

/// Ответ HTTP без сокета — чтобы формат проверялся модульно.
final class HttpReply {
  const HttpReply(this.status, this.contentType, this.body);

  final int status;
  final String contentType;
  final String body;
}

/// Тело `/health` (§11).
Map<String, Object?> healthJson(WorkerStatus status, HealthStats stats) => {
  'role': status.role.name,
  'epoch': status.epoch,
  'horizon_age_ms': stats.horizonAgeMs,
  'tournaments': [
    for (final t in stats.tournaments)
      {'id': t.id, 'cursor_lag_ms': t.cursorLagMs},
  ],
  'stages_with_error': stats.stagesWithError,
  'quarantine_open': stats.quarantineOpen,
  'recompute_queued': stats.recomputeQueued,
};

/// Текст `/metrics` (§11): те же значения, что `/health`, плюс `fold_ms`.
String metricsText(WorkerStatus status, HealthStats stats) {
  final b = StringBuffer();
  void gauge(String name, String help, Object value) {
    b
      ..writeln('# HELP $name $help')
      ..writeln('# TYPE $name gauge')
      ..writeln('$name $value');
  }

  gauge(
    'nysana_worker_active',
    '1 if this instance holds the lease, 0 if standby.',
    status.role == WorkerRole.active ? 1 : 0,
  );
  gauge(
    'nysana_worker_epoch',
    'Lease epoch (0 in standby).',
    status.epoch ?? 0,
  );
  gauge(
    'nysana_worker_horizon_age_ms',
    'Age of the oldest visible event still above the horizon.',
    stats.horizonAgeMs,
  );
  b
    ..writeln(
      '# HELP nysana_worker_cursor_lag_ms '
      'Age of the first unread event above the tournament cursor.',
    )
    ..writeln('# TYPE nysana_worker_cursor_lag_ms gauge');
  for (final t in stats.tournaments) {
    b.writeln(
      'nysana_worker_cursor_lag_ms{tournament_id="${t.id}"} '
      '${t.cursorLagMs}',
    );
  }
  gauge(
    'nysana_worker_stages_with_error',
    'Stages whose last fold recorded an error.',
    stats.stagesWithError,
  );
  gauge(
    'nysana_worker_quarantine_open',
    'Quarantined events without an outcome.',
    stats.quarantineOpen,
  );
  gauge(
    'nysana_worker_recompute_queued',
    'Queued recompute jobs.',
    stats.recomputeQueued,
  );

  final h = status.foldMs;
  b
    ..writeln('# HELP nysana_worker_fold_ms Stage fold duration.')
    ..writeln('# TYPE nysana_worker_fold_ms histogram');
  for (var i = 0; i < h.bounds.length; i++) {
    b.writeln(
      'nysana_worker_fold_ms_bucket{le="${h.bounds[i]}"} '
      '${h.bucket(i)}',
    );
  }
  b
    ..writeln('nysana_worker_fold_ms_bucket{le="+Inf"} ${h.count}')
    ..writeln('nysana_worker_fold_ms_sum ${h.sumMs}')
    ..writeln('nysana_worker_fold_ms_count ${h.count}');
  return b.toString();
}

/// Ответ на запрос [path] (§11). [stats] бросает, если БД недоступна —
/// тогда 503 и для `/health`, и для `/metrics`.
Future<HttpReply> handleRequest(
  String path,
  WorkerStatus status,
  Future<HealthStats> Function() stats,
) async {
  if (path != '/health' && path != '/metrics') {
    return const HttpReply(404, 'text/plain; charset=utf-8', 'not found\n');
  }
  final HealthStats s;
  try {
    s = await stats();
  } on Object catch (e) {
    return HttpReply(
      503,
      'application/json',
      jsonEncode({
        'role': status.role.name,
        'epoch': status.epoch,
        'error': 'database unavailable: $e',
      }),
    );
  }
  return path == '/health'
      ? HttpReply(200, 'application/json', jsonEncode(healthJson(status, s)))
      : HttpReply(
          200,
          'text/plain; version=0.0.4; charset=utf-8',
          metricsText(status, s),
        );
}

/// HTTP-сервер `/health`, `/metrics` на [port] (0 — любой свободный).
Future<HttpServer> serveHttp(
  int port,
  WorkerStatus status,
  Future<HealthStats> Function() stats,
) async {
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  server.listen((request) async {
    // Ошибка ответа (клиент ушёл, проба оборвала соединение) не должна
    // уронить процесс: необработанная асинхронная ошибка завершила бы его
    // мимо контракта кодов выхода.
    try {
      final reply = request.method == 'GET'
          ? await handleRequest(request.uri.path, status, stats)
          : const HttpReply(405, 'text/plain; charset=utf-8', 'GET only\n');
      request.response
        ..statusCode = reply.status
        ..headers.contentType = ContentType.parse(reply.contentType)
        ..write(reply.body);
      await request.response.close();
    } on Object {
      try {
        await request.response.close();
      } on Object {
        // соединения уже нет.
      }
    }
  }, onError: (Object _) {});
  return server;
}
