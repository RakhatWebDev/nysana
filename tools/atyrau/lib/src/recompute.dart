/// The real worker (`nysana_worker`), in process: `WorkerLoop` and
/// `RecomputeQueue` over `PgStore` (core spec §7.6: "пересчитывает
/// настоящий воркер").
///
/// Two uses:
/// - the import folds one tournament at a time ([InProcessWorker.catchUp]):
///   it needs the qualification projections (`proj_standing.seed`, tie
///   groups) before the bracket `stage.started` and the bracket sides before
///   each round;
/// - `atyrau recompute` ([InProcessWorker.drain]) runs the worker like its
///   main loop does (`iterate`, then one recompute-queue step) until the
///   recompute queue is empty and no tournament has events above its cursor
///   below the horizon.
///
/// The worker folds **every** tournament with pending work in the database,
/// not only the imported one: run it on a clean local stack (db reset), never
/// against a shared or production database (tools/atyrau/README.md).
library;

// nysana_worker (server/worker) has no public library: its pieces live in
// lib/src and the monorepo tool runs them in process by design (spec §4:
// "свёртка настоящим воркером").
// ignore_for_file: implementation_imports

import 'package:nysana_core/nysana_core.dart' show coreVersion;
import 'package:nysana_worker/src/lease.dart';
import 'package:nysana_worker/src/loop.dart';
import 'package:nysana_worker/src/pg_store.dart';
import 'package:nysana_worker/src/recompute.dart';
import 'package:postgres/postgres.dart';

import 'cli.dart';
import 'import/session.dart' show ImportException, openDb;

/// A worker running inside the tool. When another worker instance holds the
/// lease (a real worker is running), [catchUp] waits for that one instead.
class InProcessWorker {
  InProcessWorker._(
    this._leaseConnection,
    this.reader,
    this._store,
    this._lease,
    this._loop,
    this._queue,
  );

  final Connection _leaseConnection;

  /// A connection as `nysana_worker` (reads every table, writes only through
  /// `proj_begin`): the tool reads the projections through it.
  final Connection reader;
  final PgStore _store;
  final Lease? _lease;
  final WorkerLoop? _loop;
  final RecomputeQueue? _queue;

  /// Whether this instance holds the worker lease (else another worker
  /// runs and this one only waits for it).
  bool get active => _lease != null;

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
    final pg = PgStore(store);
    return InProcessWorker._(
      leaseConnection,
      store,
      pg,
      held ? lease : null,
      held
          ? WorkerLoop(pg, epoch: lease.epoch, coreVersion: coreVersion)
          : null,
      held
          ? RecomputeQueue(pg, epoch: lease.epoch, coreVersion: coreVersion)
          : null,
    );
  }

  /// Runs the worker until the recompute queue is empty and no tournament
  /// has admitted events above its cursor below the horizon (or [timeout]).
  /// Like the worker's main loop: jobs left `running` by an earlier instance
  /// are queued again, the core version of every tournament with a cursor is
  /// checked first, then each pass is `iterate` plus one queue step.
  Future<DrainResult> drain({
    Duration timeout = const Duration(minutes: 30),
    Duration jobBudget = const Duration(seconds: 5),
  }) async {
    final sw = Stopwatch()..start();
    final loop = _loop;
    final queue = _queue;
    var passes = 0;
    var jobs = 0;
    var requeued = 0;
    final before = await _tournamentCount();
    if (loop != null && queue != null) {
      requeued = await _store.requeueRunningJobs();
      for (final t in await _store.cursorTournaments()) {
        await queue.checkCoreVersion(t);
      }
    }
    while (true) {
      if (sw.elapsed > timeout) {
        throw ImportException(
          'recompute: the worker did not finish in ${timeout.inSeconds} s',
        );
      }
      if (loop != null && queue != null) {
        await loop.iterate();
        final ran = await queue.recomputeStep(jobBudget);
        passes++;
        if (ran) {
          jobs++;
          continue;
        }
        if ((await _store.tournamentsWithWork()).isEmpty &&
            await _queued() == 0) {
          break;
        }
      } else {
        // Another worker holds the lease: wait for it.
        if ((await _store.tournamentsWithWork()).isEmpty &&
            await _queued() == 0) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    final failed = [
      for (final r in await reader.execute(
        "select id::text from public.recompute_job where status = 'failed' "
        'order by id',
      ))
        r.first! as String,
    ];
    return DrainResult(
      passes: passes,
      jobs: jobs,
      requeued: requeued,
      tournaments: before,
      failedJobs: failed,
      waitedForAnotherWorker: loop == null,
    );
  }

  Future<int> _queued() async {
    final r = await reader.execute(
      "select count(*)::int from public.recompute_job "
      "where status in ('queued', 'running')",
    );
    return r.first.first! as int;
  }

  Future<int> _tournamentCount() async {
    final r = await reader.execute(
      'select count(*)::int from public.worker_cursor',
    );
    return r.first.first! as int;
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

/// What [InProcessWorker.drain] did.
class DrainResult {
  const DrainResult({
    required this.passes,
    required this.jobs,
    required this.requeued,
    required this.tournaments,
    required this.failedJobs,
    required this.waitedForAnotherWorker,
  });

  /// Worker passes (`iterate` + one queue step).
  final int passes;

  /// Recompute jobs processed.
  final int jobs;

  /// Jobs found `running` (an earlier instance) and queued again.
  final int requeued;

  /// Tournaments with a worker cursor when the run started.
  final int tournaments;

  /// Recompute jobs in `failed` after the run (ids).
  final List<String> failedJobs;

  /// Another worker held the lease; this run only waited for it.
  final bool waitedForAnotherWorker;
}

/// Hosts the tool may fold or reset: a local stack only.
const localDbHosts = {'127.0.0.1', 'localhost', '::1', '[::1]'};

bool isLocalDb(String dbUrl) => localDbHosts.contains(Uri.parse(dbUrl).host);

/// Slugs of the tournaments not created by the import role
/// (`import_owned = false`).
Future<List<String>> nonImportTournaments(String dbUrl) async {
  final c = await openDb(dbUrl);
  try {
    return [
      for (final r in await c.execute(
        'select slug from public.tournament where not import_owned '
        'order by slug',
      ))
        r.first! as String,
    ];
  } finally {
    await c.close();
  }
}

/// `atyrau recompute --db <url> [--force]`: the real worker in process until
/// the recompute queue is empty and every cursor is at the horizon. The same
/// guard as `run`: a local database only, and no tournament other than
/// import ones unless `--force`. Exit 1 when refused or when a recompute job
/// failed.
Future<int> recomputeCommand(
  CommandArgs args,
  StringSink out,
  StringSink err,
) => recomputeGuarded(args as RecomputeArgs, out, err);

/// [recomputeCommand] with a replaceable lookup of the other tournaments.
Future<int> recomputeGuarded(
  RecomputeArgs a,
  StringSink out,
  StringSink err, {
  Future<List<String>> Function(String dbUrl) others = nonImportTournaments,
}) async {
  if (!isLocalDb(a.dbUrl)) {
    err.writeln(
      'atyrau recompute: ${Uri.parse(a.dbUrl).host} is not a local database. '
      'The in-process worker folds every tournament in the database: a clean '
      'local stack only, never a shared or production database.',
    );
    return ExitCodes.error;
  }
  if (!a.force) {
    final o = await others(a.dbUrl);
    if (o.isNotEmpty) {
      err.writeln(
        'atyrau recompute: the database holds ${o.length} tournament(s) that '
        'are not import ones (${o.take(3).join(', ')}'
        '${o.length > 3 ? ', …' : ''}); the worker would fold them too. Use a '
        'clean local stack, or --force.',
      );
      return ExitCodes.error;
    }
  }
  final worker = await InProcessWorker.open(
    a.dbUrl,
    holder: 'atyrau-recompute',
  );
  try {
    final r = await worker.drain();
    out.writeln(
      r.waitedForAnotherWorker
          ? 'recompute: another worker holds the lease; waited until the queue '
                'was empty and every cursor at the horizon'
          : 'recompute: ${r.passes} worker pass(es), ${r.jobs} recompute '
                'job(s), ${r.requeued} requeued; queue empty, every cursor at '
                'the horizon',
    );
    if (r.failedJobs.isNotEmpty) {
      err.writeln(
        'recompute: failed recompute job(s): ${r.failedJobs.join(', ')} '
        '(see recompute_job.report)',
      );
      return ExitCodes.error;
    }
    return ExitCodes.ok;
  } finally {
    await worker.close();
  }
}
