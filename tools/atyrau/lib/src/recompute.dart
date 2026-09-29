/// The real worker (`nysana_worker`), in process: `WorkerLoop` over
/// `PgStore` until the tournament's cursor reaches the last admitted event
/// (core spec §7.6: "пересчитывает настоящий воркер").
///
/// Pulled forward from Task 9 as a minimal helper: the import needs the
/// qualification projections (`proj_standing.seed`, tie groups) before the
/// bracket `stage.started` (subproject 2 §6.5, seeds reconciliation) and the
/// bracket sides before each round. Task 9 builds the `recompute` command
/// (and the recompute queue) on it.
library;

// nysana_worker (server/worker) has no public library: its pieces live in
// lib/src and the monorepo tool runs them in process by design (spec §4:
// "свёртка настоящим воркером").
// ignore_for_file: implementation_imports

import 'package:nysana_core/nysana_core.dart' show coreVersion;
import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:postgres/postgres.dart';

import 'import/session.dart' show ImportException, openDb;

/// A worker running inside the tool. When another worker instance holds the
/// lease (a real worker is running), [catchUp] waits for that one instead.
class InProcessWorker {
  InProcessWorker._(
    this._leaseConnection,
    this.reader,
    this._lease,
    this._loop,
  );

  final Connection _leaseConnection;

  /// A connection as `nysana_worker` (reads every table, writes only through
  /// `proj_begin`): the tool reads the projections through it.
  final Connection reader;
  final Lease? _lease;
  final WorkerLoop? _loop;

  static Future<InProcessWorker> open(
    String dbUrl, {
    String holder = 'atyrau',
  }) async {
    final leaseConnection = await openDb(dbUrl);
    await leaseConnection.execute('set role nysana_worker');
    final store = await openDb(dbUrl);
    await store.execute('set role nysana_worker');
    final lease = Lease(leaseConnection, holder: holder);
    final held = await lease.tryAcquire();
    return InProcessWorker._(
      leaseConnection,
      store,
      held ? lease : null,
      held
          ? WorkerLoop(
              PgStore(store),
              epoch: lease.epoch,
              coreVersion: coreVersion,
            )
          : null,
    );
  }

  /// Folds until the cursor of [tournamentId] is at its last admitted event
  /// (or [timeout]).
  Future<void> catchUp(
    String tournamentId, {
    Duration timeout = const Duration(minutes: 10),
  }) async {
    final sw = Stopwatch()..start();
    while (!await _caughtUp(tournamentId)) {
      if (sw.elapsed > timeout) {
        throw ImportException(
          'the worker did not catch up with tournament $tournamentId in '
          '${timeout.inSeconds} s',
        );
      }
      final loop = _loop;
      if (loop != null) {
        await loop.iterate();
      } else {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  }

  Future<bool> _caughtUp(String tournamentId) async {
    final r = await reader.execute(
      Sql.named('''
select coalesce((c.cursor_tx, c.cursor_seq) >= (l.tx_id, l.seq), l.seq is null)
from (select 1) one
left join lateral (
  select tx_id, seq from public.event_log
  where tournament_id = @t::uuid and ingest_status <> 'rejected'
  order by tx_id desc, seq desc limit 1) l on true
left join public.worker_cursor c on c.tournament_id = @t::uuid'''),
      parameters: {'t': tournamentId},
    );
    return r.first.first == true;
  }

  Future<void> close() async {
    try {
      await _lease?.release();
    } finally {
      await _leaseConnection.close();
      await reader.close();
    }
  }
}
