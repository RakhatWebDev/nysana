/// `atyrau import`, part 2: the people registry (core spec §7.3).
///
/// Every imported athlete goes through a `person_claim` resolved `link`
/// (an existing person) or `create` (a new person, `consent_status =
/// unknown`), via `import_person_claim` (subproject 5 migration: the same
/// claim → decision → purge procedure, for `nysana_import` in its own
/// tournament). The decisions are kept in `registry_decisions.yaml` and
/// reused on every run: an athlete without a decision gets `create` with a
/// deterministic person id, written back to the file. The file holds
/// Firestore athlete ids and person ids only, never names.
library;

import 'package:postgres/postgres.dart' show ServerException;
import 'package:yaml/yaml.dart';

import '../firestore/model.dart';
import 'session.dart';
import 'structure.dart';

/// `link` an existing person or `create` a new one.
enum RegistryAction {
  link,
  create;

  String get wire => name;
}

class RegistryDecision {
  const RegistryDecision(this.action, this.personId);

  final RegistryAction action;
  final String personId;
}

/// A malformed `registry_decisions.yaml`.
class RegistryFormatException implements Exception {
  const RegistryFormatException(this.message);

  final String message;

  @override
  String toString() => 'registry decisions: $message';
}

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

/// The registry decisions (`registry_decisions.yaml`):
///
/// ```yaml
/// athletes:
///   "<athlete document id>": {decision: create, person_id: "<uuid>"}
///   "<athlete document id>": {decision: link, person_id: "<uuid>"}
/// ```
class RegistryDecisions {
  RegistryDecisions([Map<String, RegistryDecision>? athletes])
    : athletes = athletes ?? {};

  final Map<String, RegistryDecision> athletes;

  static RegistryDecisions parse(String text) {
    final Object? doc;
    try {
      doc = loadYaml(text);
    } on YamlException catch (e) {
      throw RegistryFormatException('invalid YAML: ${e.message}');
    }
    if (doc == null) return RegistryDecisions();
    if (doc is! YamlMap) {
      throw const RegistryFormatException('the file must be a map');
    }
    for (final k in doc.keys) {
      if (k != 'athletes') {
        throw RegistryFormatException('unknown key "$k" (expected athletes)');
      }
    }
    final section = doc['athletes'];
    if (section == null) return RegistryDecisions();
    if (section is! YamlMap) {
      throw const RegistryFormatException('athletes must be a map');
    }
    final out = <String, RegistryDecision>{};
    for (final e in section.entries) {
      final id = '${e.key}';
      final v = e.value;
      if (v is! YamlMap) {
        throw RegistryFormatException(
          'athletes.$id: expected {decision, person_id}',
        );
      }
      for (final k in v.keys) {
        if (k != 'decision' && k != 'person_id') {
          throw RegistryFormatException(
            'athletes.$id: unknown key "$k" (expected decision, person_id)',
          );
        }
      }
      final action = RegistryAction.values
          .where((a) => a.wire == v['decision'])
          .firstOrNull;
      if (action == null) {
        throw RegistryFormatException(
          'athletes.$id: decision must be link or create',
        );
      }
      final person = v['person_id'];
      if (person is! String || !_uuid.hasMatch(person)) {
        throw RegistryFormatException(
          'athletes.$id: person_id must be a lowercase uuid',
        );
      }
      out[id] = RegistryDecision(action, person);
    }
    return RegistryDecisions(out);
  }

  /// The file text, athletes sorted by id.
  String toYaml() {
    final b = StringBuffer()
      ..writeln('# Registry decisions of the ALTYN ORDA Atyrau import.')
      ..writeln('# Keys are Firestore athlete document ids; no names here.')
      ..writeln(
        '# decision: create (a new person with this id) or link (an existing',
      )
      ..writeln('# person). Written by `atyrau import`, reused on every run.')
      ..writeln('athletes:');
    final ids = athletes.keys.toList()..sort();
    if (ids.isEmpty) return '${b.toString().trimRight()} {}\n';
    for (final id in ids) {
      final d = athletes[id]!;
      b.writeln(
        '  "$id": {decision: ${d.action.wire}, person_id: "${d.personId}"}',
      );
    }
    return b.toString();
  }
}

/// Resolves every in-scope athlete through the registry. Returns athlete id
/// → person id; [decisions] gains a `create` for every athlete that had no
/// decision.
Future<Map<String, String>> importRegistry(
  ImportSession s,
  ImportPlan plan,
  StructureIds st,
  RegistryDecisions decisions,
) async {
  final out = <String, String>{};
  final ids = plan.athletes.keys.toList()..sort();
  for (final id in ids) {
    final a = plan.athletes[id]!;
    final d = decisions.athletes[id] ??= RegistryDecision(
      RegistryAction.create,
      st.ids.of('person/$id'),
    );
    try {
      final r = await s.query(
        '''
select public.import_person_claim(@claim::uuid, @t::uuid, @del::uuid, @family, @given,
  @sex, @country, @action, @person::uuid)::text''',
        {
          'claim': st.ids.of('claim/$id'),
          't': st.tournament,
          'del': st.delegation(a.country),
          // The old app stores one fullName; it is kept whole (no guessing
          // which part is the family name) and purged from the claim.
          'family': a.fullName.trim(),
          'given': '',
          'sex': a.category == Category.womens ? 'f' : 'm',
          'country': a.country,
          'action': d.action.wire,
          'person': d.personId,
        },
      );
      out[id] = r.first.first! as String;
    } on Exception catch (e) {
      throw ImportException(
        'registry: athletes/$id (${d.action.wire} ${d.personId}) failed: '
        '${_reason(e)}',
      );
    }
  }
  return out;
}

/// The database reason without row data (a failing statement's detail may
/// quote parameters, including a name).
String _reason(Exception e) {
  final text = '$e';
  for (final code in [
    'claim_already_resolved',
    'unknown person',
    'not_authorized',
  ]) {
    if (text.contains(code)) return code;
  }
  return e is ServerException ? 'SQLSTATE ${e.code}' : '${e.runtimeType}';
}
