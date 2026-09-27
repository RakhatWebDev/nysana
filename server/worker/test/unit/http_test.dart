import 'dart:convert';
import 'dart:io';

import 'package:nysana_worker/src/http.dart';
import 'package:nysana_worker/src/store.dart';
import 'package:test/test.dart';

const _stats = HealthStats(
  horizonAgeMs: 120,
  tournaments: [
    TournamentLag(id: 't1', cursorLagMs: 0),
    TournamentLag(id: 't2', cursorLagMs: 850),
  ],
  stagesWithError: 1,
  quarantineOpen: 2,
  recomputeQueued: 3,
);

Future<HealthStats> _ok() async => _stats;
Future<HealthStats> _down() async => throw StateError('connection refused');

WorkerStatus _active() => WorkerStatus()
  ..role = WorkerRole.active
  ..epoch = 7;

void main() {
  group('/health', () {
    test('active: every §11 field, 200', () async {
      final r = await handleRequest('/health', _active(), _ok);

      expect(r.status, 200);
      expect(r.contentType, 'application/json');
      expect(jsonDecode(r.body), {
        'role': 'active',
        'epoch': 7,
        'horizon_age_ms': 120,
        'tournaments': [
          {'id': 't1', 'cursor_lag_ms': 0},
          {'id': 't2', 'cursor_lag_ms': 850},
        ],
        'stages_with_error': 1,
        'quarantine_open': 2,
        'recompute_queued': 3,
      });
    });

    test('standby is 200 too, with a null epoch', () async {
      final r = await handleRequest('/health', WorkerStatus(), _ok);

      expect(r.status, 200);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['role'], 'standby');
      expect(body['epoch'], isNull);
    });

    test('503 when the store cannot reach the database', () async {
      final r = await handleRequest('/health', _active(), _down);

      expect(r.status, 503);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['role'], 'active');
      expect(body['error'], contains('connection refused'));
    });
  });

  group('/metrics', () {
    test('the /health values as Prometheus gauges', () async {
      final r = await handleRequest('/metrics', _active(), _ok);

      expect(r.status, 200);
      expect(r.contentType, startsWith('text/plain; version=0.0.4'));
      final lines = r.body.split('\n');
      expect(
        lines,
        containsAll([
          '# TYPE nysana_worker_active gauge',
          'nysana_worker_active 1',
          'nysana_worker_epoch 7',
          'nysana_worker_horizon_age_ms 120',
          'nysana_worker_cursor_lag_ms{tournament_id="t1"} 0',
          'nysana_worker_cursor_lag_ms{tournament_id="t2"} 850',
          'nysana_worker_stages_with_error 1',
          'nysana_worker_quarantine_open 2',
          'nysana_worker_recompute_queued 3',
        ]),
      );
    });

    test('fold_ms is a cumulative histogram', () async {
      final status = _active();
      status.foldMs
        ..observe(const Duration(microseconds: 500))
        ..observe(const Duration(milliseconds: 7))
        ..observe(const Duration(seconds: 10));

      final r = await handleRequest('/metrics', status, _ok);

      expect(
        r.body.split('\n'),
        containsAll([
          '# TYPE nysana_worker_fold_ms histogram',
          'nysana_worker_fold_ms_bucket{le="1"} 1',
          'nysana_worker_fold_ms_bucket{le="5"} 1',
          'nysana_worker_fold_ms_bucket{le="10"} 2',
          'nysana_worker_fold_ms_bucket{le="5000"} 2',
          'nysana_worker_fold_ms_bucket{le="+Inf"} 3',
          'nysana_worker_fold_ms_sum 10007.5',
          'nysana_worker_fold_ms_count 3',
        ]),
      );
    });

    test('standby reports active 0 and epoch 0', () async {
      final r = await handleRequest('/metrics', WorkerStatus(), _ok);

      expect(
        r.body.split('\n'),
        containsAll(['nysana_worker_active 0', 'nysana_worker_epoch 0']),
      );
    });

    test('503 without the database', () async {
      final r = await handleRequest('/metrics', _active(), _down);
      expect(r.status, 503);
    });
  });

  test('unknown paths are 404', () async {
    final r = await handleRequest('/', _active(), _ok);
    expect(r.status, 404);
  });

  test('serveHttp answers over a real socket', () async {
    final server = await serveHttp(0, _active(), _ok);
    addTearDown(() => server.close(force: true));
    final client = HttpClient();
    addTearDown(client.close);

    final request = await client.get('127.0.0.1', server.port, '/health');
    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();

    expect(response.statusCode, 200);
    expect(response.headers.contentType?.mimeType, 'application/json');
    expect((jsonDecode(body) as Map)['role'], 'active');
  });
}
