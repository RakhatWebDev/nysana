import 'package:nysana_worker/src/config.dart';
import 'package:test/test.dart';

void main() {
  group('WorkerConfig.fromEnv', () {
    test('a minimal environment fills in the defaults', () {
      final config = WorkerConfig.fromEnv({'NYSANA_DB_URL': 'postgres://h/db'});

      expect(config.dbUrl, 'postgres://h/db');
      expect(config.holder, isNotEmpty);
      expect(config.httpPort, greaterThan(0));
      expect(config.pollMs, 1000);
      expect(config.recomputeBudgetMs, 200);
      expect(config.selfCheckEvery, greaterThan(0));
    });

    test('every value can be overridden', () {
      final config = WorkerConfig.fromEnv({
        'NYSANA_DB_URL': 'postgres://h/db',
        'NYSANA_WORKER_HOLDER': 'worker-1',
        'NYSANA_HTTP_PORT': '9090',
        'NYSANA_POLL_MS': '500',
        'NYSANA_RECOMPUTE_BUDGET_MS': '50',
        'NYSANA_SELF_CHECK_EVERY': '10',
      });

      expect(config.holder, 'worker-1');
      expect(config.httpPort, 9090);
      expect(config.pollMs, 500);
      expect(config.recomputeBudgetMs, 50);
      expect(config.selfCheckEvery, 10);
    });

    test('a missing NYSANA_DB_URL throws ConfigError(NYSANA_DB_URL)', () {
      expect(
        () => WorkerConfig.fromEnv({}),
        throwsA(
          isA<ConfigError>().having(
            (e) => e.variable,
            'variable',
            'NYSANA_DB_URL',
          ),
        ),
      );
    });

    test('an empty NYSANA_DB_URL is treated as missing', () {
      expect(
        () => WorkerConfig.fromEnv({'NYSANA_DB_URL': ''}),
        throwsA(
          isA<ConfigError>().having(
            (e) => e.variable,
            'variable',
            'NYSANA_DB_URL',
          ),
        ),
      );
    });

    test('a non-numeric NYSANA_POLL_MS throws ConfigError(NYSANA_POLL_MS)', () {
      expect(
        () => WorkerConfig.fromEnv({
          'NYSANA_DB_URL': 'postgres://h/db',
          'NYSANA_POLL_MS': 'soon',
        }),
        throwsA(
          isA<ConfigError>().having(
            (e) => e.variable,
            'variable',
            'NYSANA_POLL_MS',
          ),
        ),
      );
    });
  });
}
