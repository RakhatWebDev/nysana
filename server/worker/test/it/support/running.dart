import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nysana_worker/src/config.dart';
import 'package:nysana_worker/src/app.dart';
import 'package:nysana_worker/src/log.dart';
import 'package:test/test.dart';

final workerDbUrl =
    'postgres://postgres:'
    '${Platform.environment['NYSANA_DB_PASSWORD'] ?? 'postgres'}@'
    '${Platform.environment['NYSANA_DB_HOST'] ?? '127.0.0.1'}:'
    '${Platform.environment['NYSANA_DB_PORT'] ?? '54322'}/postgres';

WorkerConfig workerConfig({String holder = 'app-test'}) => WorkerConfig(
  dbUrl: workerDbUrl,
  holder: holder,
  httpPort: 0,
  pollMs: 50,
  recomputeBudgetMs: 200,
  selfCheckEvery: 0,
);

/// Один запущенный `runWorker` — код выхода, порт HTTP, остановка.
final class WorkerRun {
  WorkerRun(WorkerConfig config) {
    exitCode = runWorker(
      config,
      log: Log(logs),
      stop: _stop.future,
      onHttp: (s) => _port.complete(s.port),
    )..then((_) => exited = true);
  }

  final logs = StringBuffer();
  final _stop = Completer<void>();
  final _port = Completer<int>();
  late final Future<int> exitCode;
  var exited = false;

  void stop() {
    if (!_stop.isCompleted) _stop.complete();
  }

  Future<(int, Map<String, Object?>)> health() async {
    final port = await _port.future;
    final client = HttpClient();
    try {
      final response = await (await client.get(
        '127.0.0.1',
        port,
        '/health',
      )).close();
      final body = await response.transform(utf8.decoder).join();
      return (response.statusCode, jsonDecode(body) as Map<String, Object?>);
    } finally {
      client.close();
    }
  }

  Future<Map<String, Object?>> waitForRole(String role) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (DateTime.now().isBefore(deadline)) {
      if (exited) fail('worker exited before becoming $role; logs:\n$logs');
      final (_, body) = await health();
      if (body['role'] == role) return body;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    fail('worker never became $role; logs:\n$logs');
  }
}
