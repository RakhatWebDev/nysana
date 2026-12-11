/// `atyrau import --live`: the athletes of a running ALTYN ORDA tournament
/// linked to the people `announce` put into the tournament (system map T03,
/// design `docs/superpowers/specs/2026-12-11-january-tournament-announce-and-live-transfer-design.md`).
///
/// An athlete is a Nysana person when its document carries `nysanaId` (if
/// ALTYN ORDA gets the field, T02), or when exactly one row of
/// `registration.csv` has the same normalised FullName, Country and
/// Category. A linked athlete goes to the registry as `link` and takes the
/// person's announced entry; an unlinked one is created as in the Atyrau
/// import. Notes name athletes by document id and Nysana ID only.
library;

import '../announce.dart';
import '../firestore/model.dart';
import 'registry.dart';
import 'session.dart';
import 'structure.dart';

/// What linking found, for the report.
class LiveLinks {
  /// Firestore athlete id → Nysana ID number.
  final Map<String, int> nysanaOf = {};
  final List<ImportNote> notes = [];
}

/// The bracket size of every announced programme (from its tournament
/// discipline's params), so the live import seeds the bracket the
/// tournament was announced with.
Future<Map<(Discipline, Category), int>> announcedBracketSizes(
  ImportSession s,
  ImportIds ids,
) async {
  final st = StructureIds(ids);
  final out = <(Discipline, Category), int>{};
  for (final d in importedDisciplines) {
    for (final c in Category.values) {
      final r = await s.query(
        '''
select td.params -> 'stages' -> 1 -> 'params' -> 'bracket_size' ->> 'size'
from public.competition co
join public.tournament_discipline td on td.id = co.tournament_discipline_id
where co.id = @c::uuid''',
        {'c': st.competition(d, c)},
      );
      if (r.isEmpty || r.first.first == null) continue;
      final size = int.tryParse('${r.first.first}');
      if (size != null) out[(d, c)] = size;
    }
  }
  return out;
}

/// Links the in-scope athletes of [plan] to Nysana IDs and writes `link`
/// decisions into [registry] for athletes without a decision. An athlete
/// whose decision in `registry_decisions.yaml` already says otherwise keeps
/// it (the operator's correction wins) and is noted.
Future<LiveLinks> linkAthletes(
  ImportPlan plan,
  List<RegistrationRow> registration,
  String dbUrl,
  RegistryDecisions registry,
) async {
  final links = LiveLinks();
  String key(String name, String country, Category? c) =>
      '${normalizeName(name)}|${country.trim().toUpperCase()}|${c?.wire}';
  final byKey = <String, List<RegistrationRow>>{};
  for (final r in registration) {
    if (r.nysanaNo == null) continue;
    byKey.putIfAbsent(key(r.fullName, r.country, r.category), () => []).add(r);
  }
  final ids = plan.athletes.keys.toList()..sort();
  for (final id in ids) {
    final a = plan.athletes[id]!;
    final own = a.nysanaId == null ? null : parseNysanaId(a.nysanaId!);
    if (a.nysanaId != null && own == null) {
      links.notes.add(
        ImportNote('link', 'athletes/$id', 'nysanaId is not a Nysana ID'),
      );
    }
    if (own != null) {
      links.nysanaOf[id] = own;
      continue;
    }
    final rows = byKey[key(a.fullName, a.country, a.category)] ?? const [];
    final nos = {for (final r in rows) r.nysanaNo!};
    if (nos.length == 1) {
      links.nysanaOf[id] = nos.single;
    } else {
      links.notes.add(
        ImportNote(
          'link',
          'athletes/$id',
          nos.isEmpty
              ? 'no row of registration.csv with this name, country and '
                    'category: a new person (link it in '
                    'registry_decisions.yaml if it is a known one)'
              : '${nos.length} rows of registration.csv match '
                    '(${nos.map(nysanaIdText).join(', ')}): not linked, '
                    'decide in registry_decisions.yaml',
        ),
      );
    }
  }
  if (links.nysanaOf.isEmpty) return links;
  final (people, _) = await lookupPeople(dbUrl, links.nysanaOf.values);
  for (final id in links.nysanaOf.keys.toList()..sort()) {
    final no = links.nysanaOf[id]!;
    final person = people[no];
    if (person == null) {
      links.nysanaOf.remove(id);
      links.notes.add(
        ImportNote(
          'link',
          'athletes/$id',
          '${nysanaIdText(no)} is unknown or removed: not linked',
        ),
      );
      continue;
    }
    final had = registry.athletes[id];
    if (had == null) {
      registry.athletes[id] = RegistryDecision(
        RegistryAction.link,
        person.personId,
      );
    } else if (had.personId != person.personId) {
      links.notes.add(
        ImportNote(
          'link',
          'athletes/$id',
          '${nysanaIdText(no)} differs from registry_decisions.yaml '
              '(${had.action.wire} ${had.personId}): the file is kept',
        ),
      );
    }
  }
  return links;
}

/// Points every athlete whose person already has an entry in the
/// programme's competition (the announced one) at that entry
/// ([StructureIds.entryOverrides]). Two athletes of one programme on one
/// person stop the import.
Future<void> useAnnouncedEntries(
  ImportSession s,
  ImportPlan plan,
  StructureIds st,
  Map<String, String> persons,
  LiveLinks links,
) async {
  var linked = 0;
  for (final p in plan.programs) {
    final d = p.discipline;
    final rows = await s.query(
      '''
select m.person_id::text, e.id::text from public.entry e
join public.entry_member m on m.entry_id = e.id
where e.competition_id = @c::uuid''',
      {'c': st.competition(d, p.category)},
    );
    final entryOf = {for (final r in rows) r[0]! as String: r[1]! as String};
    final taken = <String, String>{};
    for (final id in p.athleteIds) {
      final person = persons[id];
      final entry = person == null ? null : entryOf[person];
      if (entry == null || entry == st.entry(d, id)) continue;
      final other = taken[entry];
      if (other != null) {
        throw ImportException(
          '${p.key}: athletes/$other and athletes/$id are the same person; '
          'fix the link in registry_decisions.yaml',
        );
      }
      taken[entry] = id;
      st.entryOverrides[(d, id)] = entry;
      linked++;
    }
    final own = {for (final id in p.athleteIds) st.entry(d, id)};
    final missing = entryOf.values
        .where((e) => !own.contains(e) && !taken.containsKey(e))
        .length;
    if (missing > 0) {
      links.notes.add(
        ImportNote(
          'link',
          p.key,
          '$missing announced entr${missing == 1 ? 'y has' : 'ies have'} no '
              'athlete in ALTYN ORDA (yet)',
        ),
      );
    }
  }
  links.notes.add(
    ImportNote(
      'link',
      'athletes',
      '$linked athlete programme(s) use an announced entry; '
          '${links.nysanaOf.length} athlete(s) linked by Nysana ID',
    ),
  );
}
