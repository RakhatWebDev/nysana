/// Whether the core's projections of a tournament can be trusted: every
/// started stage has a `proj_stage_status` row without a fold error, folded
/// by the core version this tool runs, up to the stage's last admitted event
/// (final review, probe 2). `import` and `compare` exit 2 on any problem.
library;

import 'package:nysana_core/nysana_core.dart' show coreVersion;
import 'package:postgres/postgres.dart';

/// One report line per started stage of [tournamentId] whose projections
/// are missing, failed, of another core version or behind the journal.
/// Ids, versions and sequence numbers only: the fold's error text is not
/// printed. [labels] names stages (stage id → programme label); others are
/// named by id. [c] reads as `nysana_worker` (or any role that may call
/// `nysana_private.admitted`).
Future<List<String>> stageHealthProblems(
  Session c,
  String tournamentId, {
  Map<String, String> labels = const {},
  String version = coreVersion,
}) async {
  final rows = await c.execute(
    Sql.named('''
select s.id::text as id, ps.stage_id is not null as has_row,
       ps.error is not null as failed, ps.core_version,
       ps.computed_at_seq,
       (select max(l.seq) from public.event_log l
         where l.stage_id = s.id and nysana_private.admitted(l)) as last_seq
from public.stage s
left join public.proj_stage_status ps on ps.stage_id = s.id
where s.tournament_id = @t::uuid and s.started_at is not null
order by s.id'''),
    parameters: {'t': tournamentId},
  );
  final out = <String>[];
  for (final row in rows) {
    final r = row.toColumnMap();
    final id = r['id']! as String;
    final name = '`${labels[id] ?? 'stage $id'}`';
    if (r['has_row'] != true) {
      out.add('$name: no projection (proj_stage_status has no row)');
      continue;
    }
    if (r['failed'] == true) {
      out.add('$name: the core fold failed (proj_stage_status.error is set)');
    }
    final v = r['core_version'] as String?;
    if (v != version) {
      out.add('$name: folded by core $v, this tool runs core $version');
    }
    final at = r['computed_at_seq'] as int?;
    final last = r['last_seq'] as int?;
    if (last != null && (at == null || at < last)) {
      out.add(
        '$name: projections behind the journal (computed at seq $at, last '
        'admitted event seq $last)',
      );
    }
  }
  return out;
}
