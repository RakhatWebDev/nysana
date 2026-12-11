@Tags(['it'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:atyrau/src/announce.dart';
import 'package:atyrau/src/firestore/model.dart';
import 'package:atyrau/src/firestore/reader.dart';
import 'package:atyrau/src/import/command.dart';
import 'package:atyrau/src/import/registry.dart';
import 'package:atyrau/src/import/session.dart';
import 'package:atyrau/src/import/structure.dart';
import 'package:atyrau/src/precheck.dart';
import 'package:atyrau/src/synth.dart';
import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support.dart';

/// A copy of the export in [src] with athletes and matches rewritten, and
/// the manifest's hashes and counts made to fit.
FirestoreExport variant(
  String src,
  String dst, {
  Map<String, Object?> Function(String id, Map<String, Object?> a)? athlete,
  bool Function(String id)? keepMatch,
}) {
  Directory(dst).createSync(recursive: true);
  for (final f in Directory(src).listSync().whereType<File>()) {
    f.copySync('$dst/${f.uri.pathSegments.last}');
  }
  final manifest =
      jsonDecode(File('$dst/manifest.json').readAsStringSync())
          as Map<String, Object?>;
  void rewrite(String name, Map<String, Object?> docs) {
    final bytes = utf8.encode(jsonEncode(docs));
    File('$dst/$name.json').writeAsBytesSync(bytes);
    (manifest['files']! as Map<String, Object?>)['$name.json'] = sha256
        .convert(bytes)
        .toString();
    ((manifest['collections']! as Map<String, Object?>)[name]!
            as Map<String, Object?>)['documents'] =
        docs.length;
  }

  final athletes =
      jsonDecode(File('$dst/athletes.json').readAsStringSync())
          as Map<String, Object?>;
  if (athlete != null) {
    rewrite('athletes', {
      for (final e in athletes.entries)
        e.key: athlete(e.key, e.value! as Map<String, Object?>),
    });
  }
  if (keepMatch != null) {
    final matches =
        jsonDecode(File('$dst/matches.json').readAsStringSync())
            as Map<String, Object?>;
    rewrite('matches', {
      for (final e in matches.entries)
        if (keepMatch(e.key)) e.key: e.value,
    });
  }
  File('$dst/manifest.json').writeAsStringSync(jsonEncode(manifest));
  return readExport(dst);
}

const _ends = {
  'puta_rounds': 'r',
  'jamby_rounds': 'round_',
  'qalqan_rounds': 'round_',
};

/// [a] with only the first [n] ends of every discipline and its audit time
/// moved by [shift] (the old app moves `lastEnteredAt` with every end).
Map<String, Object?> firstEnds(
  Map<String, Object?> a,
  int n, {
  Duration shift = Duration.zero,
}) {
  final out = {...a};
  for (final MapEntry(key: field, value: prefix) in _ends.entries) {
    final ends = a[field];
    if (ends is! Map) continue;
    out[field] = {
      for (final e in ends.entries)
        if (int.parse('${e.key}'.substring(prefix.length)) <= n) e.key: e.value,
    };
  }
  final t = a['lastEnteredAt'];
  if (t is Map && shift != Duration.zero) {
    out['lastEnteredAt'] = {
      ...t,
      'seconds': (t['seconds']! as int) + shift.inSeconds,
    };
  }
  return out;
}

void main() {
  late Connection admin;
  late String operator;
  late Directory dir;
  late PrecheckDecisions decisions;
  late FirestoreExport full;
  late String slug;
  late TournamentSpec spec;
  late List<RegistrationRow> registration;
  late ImportPlan livePlan;

  /// Athletes left out of registration.csv (late registrations).
  late Set<String> unlisted;

  /// An athlete with a target who never shoots in [dnsProgram] (and is in
  /// none of its matches).
  late String dnsAthlete;
  late ProgramPlan dnsProgram;

  Map<String, Object?> noShow(String id, Map<String, Object?> a) {
    if (id != dnsAthlete) return a;
    final field = switch (dnsProgram.discipline) {
      Discipline.puta => 'puta_rounds',
      Discipline.jamby => 'jamby_rounds',
      _ => 'qalqan_rounds',
    };
    return {...a, field: <String, Object?>{}};
  }

  Future<int> scalar(String sql, [Map<String, Object?> p = const {}]) async =>
      (await admin.execute(Sql.named(sql), parameters: p)).first.first! as int;

  Future<ImportResult> live(
    FirestoreExport ex,
    RegistryDecisions registry, {
    bool finalRun = false,
  }) => runImport(
    export: ex,
    dbUrl: itDbUrl,
    operator: operator,
    decisions: decisions,
    registry: registry,
    slug: slug,
    live: true,
    registration: registration,
    finalRun: finalRun,
  );

  setUpAll(() async {
    admin = await openAdmin();
    operator = await createOperator(admin);
    dir = tempDir('atyrau_it_live_');
    synth(1).writeTo(dir.path);
    decisions = PrecheckDecisions.parse(
      File('${dir.path}/precheck_decisions.yaml').readAsStringSync(),
    );
    full = readExport('${dir.path}/export');
    livePlan = planImport(full, decisions: decisions, live: true);
    slug = uniqueSlug('live');
    dnsProgram = livePlan.programs.last;
    final inMatches = {
      for (final e in full.matches.entries)
        if (parseMatchId(e.key) case final m?
            when m.discipline == dnsProgram.discipline &&
                m.category == dnsProgram.category) ...[
          ?e.value.athlete1Id,
          ?e.value.athlete2Id,
        ],
    };
    dnsAthlete = dnsProgram.athleteIds.lastWhere(
      (id) =>
          !inMatches.contains(id) &&
          livePlan.targets.containsKey((dnsProgram.discipline, id)),
    );

    // People with Nysana IDs, as the participant list gives them.
    final ids = livePlan.athletes.keys.toList()..sort();
    unlisted = {ids[0], ids[1]};
    final rows = <String>['FullName,Country,Category,Disciplines,NysanaId'];
    for (final id in ids) {
      if (unlisted.contains(id)) continue;
      final a = livePlan.athletes[id]!;
      final no = await scalar(
        '''
insert into public.person (family_name, given_name, sex)
values (@n, '', @sex) returning nysana_no::int''',
        {'n': a.fullName, 'sex': a.category == Category.mens ? 'm' : 'f'},
      );
      final ds = [
        for (final p in livePlan.programs)
          if (p.athleteIds.contains(id)) p.discipline.wire,
      ];
      rows.add(
        '${a.fullName},${a.country},${a.category!.wire},${ds.join('|')},'
        '${nysanaIdText(no)}',
      );
    }
    registration = parseRegistration(rows.join('\n'));
    final programs = [
      for (final p in livePlan.programs)
        '  - {discipline: ${p.discipline.wire}, category: ${p.category.wire}, '
            'bracket_size: ${full.bracketConfigs.values.where((b) => b.discipline == p.discipline && b.category == p.category).firstOrNull?.size ?? 32}}',
    ];
    spec = TournamentSpec.parse('''
slug: $slug
name: {kk: "Қаңтар турнирі", ru: "Январский турнир", en: "January tournament"}
starts_on: "2027-01-28"
ends_on: "2027-01-30"
venue: Almaty
timezone: Asia/Almaty
visibility: public
programs:
${programs.join('\n')}
''');
  });

  test('announce: the tournament is «Скоро» with every listed person entered; '
      'a repeat run adds nothing', () async {
    final first = await runAnnounce(
      spec: spec,
      rows: registration,
      dbUrl: itDbUrl,
      operator: operator,
    );
    final expected = [for (final r in registration) ...r.disciplines].length;
    expect(first.added, expected);
    expect(first.status, 'entries_open, public');
    final ids = ImportIds(slug);
    expect(
      await scalar(
        'select count(*)::int from public.entry_member m '
        'join public.person p on p.id = m.person_id '
        'where m.tournament_id = @t::uuid and p.nysana_no is not null',
        {'t': ids.tournament},
      ),
      expected,
    );
    // The app's «Скоро» list reads public_tournament.
    expect(
      await scalar(
        "select count(*)::int from public.public_tournament where id = @t::uuid "
        "and status = 'entries_open'",
        {'t': ids.tournament},
      ),
      1,
    );
    final again = await runAnnounce(
      spec: spec,
      rows: registration,
      dbUrl: itDbUrl,
      operator: operator,
    );
    expect(again.added, 0);
    expect(again.entries, first.entries);
  });

  test('announce refuses an unknown Nysana ID before writing', () async {
    final bad = parseRegistration(
      'FullName,Country,Category,Disciplines,NysanaId\n'
      'X Y,KZ,Mens,${livePlan.programs.first.discipline.wire},KZ-999999999',
    );
    await expectLater(
      runAnnounce(
        spec: TournamentSpec.parse('''
slug: ${uniqueSlug('bad')}
name: {kk: a, ru: a, en: a}
starts_on: "2027-01-28"
ends_on: "2027-01-28"
timezone: Asia/Almaty
programs:
  - {discipline: ${livePlan.programs.first.discipline.wire}, category: Mens}
'''),
        rows: bad,
        dbUrl: itDbUrl,
        operator: operator,
      ),
      throwsA(
        isA<AnnounceFormatException>().having(
          (e) => '$e',
          'message',
          contains('KZ-999999999'),
        ),
      ),
    );
  });

  test('live: mid-qualification, then unchanged, then the whole day, then '
      '--final', () async {
    final registry = RegistryDecisions();
    final t = ImportIds(slug).tournament;
    Future<int> events(String type) => scalar(
      'select count(*)::int from public.event_log '
      'where tournament_id = @t::uuid and type = @ty',
      {'t': t, 'ty': type},
    );

    // 1. Three ends shot, no bracket yet.
    final early = variant(
      '${dir.path}/export',
      '${dir.path}/early',
      athlete: (id, a) => noShow(id, firstEnds(a, 3)),
      keepMatch: (_) => false,
    );
    final r1 = await live(early, registry);
    expect(
      await scalar(
        'select count(*)::int from public.tournament '
        "where id = @t::uuid and status = 'running'",
        {'t': t},
      ),
      1,
    );
    expect(await events('stage.legacy_certified'), 0);
    expect(await events('tie.resolved'), 0);
    expect(
      await scalar(
        "select count(*)::int from public.stage where tournament_id = @t::uuid "
        "and kind = 'elimination' and started_at is not null",
        {'t': t},
      ),
      0,
    );
    expect(
      r1.events.notes.where((n) => n.section == 'in_progress'),
      isNotEmpty,
    );
    // Listed athletes use the announced entries: no entry beyond the
    // announced ones but those of the two unlisted athletes.
    final announced = [for (final r in registration) ...r.disciplines].length;
    final unlistedEntries = [
      for (final p in livePlan.programs)
        for (final id in p.athleteIds)
          if (unlisted.contains(id)) id,
    ].length;
    expect(
      await scalar(
        'select count(*)::int from public.entry where tournament_id = @t::uuid',
        {'t': t},
      ),
      announced + unlistedEntries,
    );
    for (final id in livePlan.athletes.keys) {
      expect(
        registry.athletes[id]!.action,
        unlisted.contains(id) ? RegistryAction.create : RegistryAction.link,
      );
    }

    // 2. The same results, audit times moved: only duplicates.
    final moved = variant(
      '${dir.path}/export',
      '${dir.path}/moved',
      athlete: (id, a) =>
          noShow(id, firstEnds(a, 3, shift: const Duration(minutes: 20))),
      keepMatch: (_) => false,
    );
    final r2 = await live(moved, registry);
    expect(
      r2.events.outcomes.where((o) => o.result.status != 'duplicate'),
      isEmpty,
      reason: 'an unchanged result must be a duplicate',
    );

    // 3. The whole day; one end changed after it was carried over.
    final changedId = livePlan.programs.first.athleteIds.firstWhere(
      (id) => !unlisted.contains(id),
    );
    final field = switch (livePlan.programs.first.discipline) {
      Discipline.puta => ('puta_rounds', 'r1'),
      Discipline.jamby => ('jamby_rounds', 'round_1'),
      _ => ('qalqan_rounds', 'round_1'),
    };
    final day = variant(
      '${dir.path}/export',
      '${dir.path}/day',
      athlete: (id, a) {
        a = noShow(id, a);
        if (id != changedId) return a;
        final ends = {...a[field.$1]! as Map<String, Object?>};
        ends[field.$2] = ((ends[field.$2]! as int) + 1) % 5;
        return {...a, field.$1: ends};
      },
    );
    final r3 = await live(day, registry);
    expect(
      r3.events.outcomes
          .where((o) => o.result.status == 'duplicate_mismatch')
          .map((o) => o.key),
      contains(
        'end/${livePlan.programs.first.discipline.wire}/$changedId/1/entered',
      ),
    );
    expect(await events('stage.legacy_certified'), greaterThan(0));
    // The athlete who never shot does not hold the qualification back.
    expect(
      r3.events.notes.where(
        (n) => n.path == 'athletes/$dnsAthlete' && n.section == 'not_played',
      ),
      hasLength(1),
    );
    expect(
      r3.events.notes.where(
        (n) =>
            n.section == 'not_certified' &&
            n.path == '${dnsProgram.key} qualification',
      ),
      isEmpty,
    );
    expect(
      await scalar(
        "select count(*)::int from public.stage where tournament_id = @t::uuid "
        "and kind = 'elimination' and started_at is not null",
        {'t': t},
      ),
      greaterThan(0),
    );
    expect(
      await scalar(
        'select count(*)::int from public.tournament '
        "where id = @t::uuid and status = 'running'",
        {'t': t},
      ),
      1,
    );

    // 4. The day is over.
    await live(day, registry, finalRun: true);
    expect(
      await scalar(
        'select count(*)::int from public.tournament '
        "where id = @t::uuid and status = 'closed'",
        {'t': t},
      ),
      1,
    );
  });
}
