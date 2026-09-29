import '../events/catalog.dart';
import '../events/event.dart';
import '../util/canonical_json.dart';
import '../util/stable_sort.dart';
import '../validate_event.dart';
import 'samples.dart';
import 'sql_literal.dart';

const conformanceTestFile = 'supabase/tests/generated/conformance.test.sql';

/// Все причины, которые может вернуть validateEvent (после отображения
/// ошибок схемы). Триггер обязан отвечать ими же (дополнение §3).
const List<String> coreReasonCodes = [
  'unknown_type',
  'payload_schema',
  'not_enabled_in_v1',
  'legacy_only',
  'not_allowed_for_legacy_import',
  'draw_not_allowed_for_legacy_import',
  'supersedes_required',
  'supersedes_not_allowed',
  'paper_requires_on_behalf_of',
  'paper_requires_reason',
  'on_behalf_requires_paper',
];

final class ConformanceCase {
  final String name;

  /// staff — член турнира; import — роль nysana_import в турнире импорта.
  final String actor;
  final Map<String, Object?> envelope;
  final List<String> expected;

  const ConformanceCase(this.name, this.actor, this.envelope, this.expected);
}

const _stage = '00000000-0000-7000-8000-00000000b001';
const _target = '00000000-0000-7000-8000-00000000c009';
const _judge = '00000000-0000-7000-8000-00000000f001';
const _legacyAt = '2026-09-11T10:00:00Z';

String _mapReason(String r) => r.startsWith(r'$')
    ? (r.contains('unknown event type') ? 'unknown_type' : 'payload_schema')
    : r;

List<String> _expected(Map<String, Object?> env) {
  final check = validateEvent(
    Event(
      eventId: 'conformance',
      type: env['type']! as String,
      stageId: _stage,
      authorPersonId: 'author',
      onBehalfOfPersonId: env['on_behalf_of_person_id'] as String?,
      source: env['source']! as String,
      supersedesEventId: env['supersedes_event_id'] as String?,
      effectiveAtMs: 0,
      payload: env['payload']! as Map<String, Object?>,
    ),
  );
  return switch (check) {
    EventOk() => const [],
    EventInvalid(:final reasons) => [
      for (final r in reasons.map(_mapReason).toSet()) r,
    ],
  };
}

ConformanceCase _case(String name, String actor, Map<String, Object?> env) =>
    ConformanceCase(name, actor, env, _expected(env));

Map<String, Object?> _envelope(
  String type,
  Map<String, Object?> payload, {
  String? source,
  bool? supersedes,
  bool recordedAt = true,
}) {
  final legacy = eventCatalog[type]?.legacyOnly ?? false;
  final src = source ?? (legacy ? 'legacy_import' : 'device');
  final needsTarget =
      supersedes ?? (type == 'score.corrected' || type == 'score.voided');
  return {
    'type': type,
    'payload': payload,
    'source': src,
    if (src == 'legacy_import' && recordedAt) 'client_recorded_at': _legacyAt,
    if (needsTarget) 'supersedes_event_id': _target,
  };
}

String _actorFor(Map<String, Object?> env) =>
    env['source'] == 'legacy_import' ? 'import' : 'staff';

List<ConformanceCase> conformanceCases() {
  final cases = <ConformanceCase>[];
  final types = stableSorted(eventCatalog.keys, (a, b) => a.compareTo(b));
  for (final type in types) {
    final sample = samplePayloads[type]!;
    void add(String name, Map<String, Object?> env) =>
        cases.add(_case(name, _actorFor(env), env));
    add('$type valid', _envelope(type, sample));
    add('$type extra field', _envelope(type, {...sample, 'zz_extra': 1}));
    if (sample.isNotEmpty) {
      final key = stableSorted(sample.keys, (a, b) => a.compareTo(b)).first;
      add('$type wrong type of $key', _envelope(type, {...sample, key: true}));
    }
  }
  final entered = samplePayloads['score.entered']!;
  cases
    ..add(
      _case('unknown type', 'staff', {
        'type': 'no.such_type',
        'payload': <String, Object?>{},
        'source': 'device',
      }),
    )
    ..add(
      _case(
        'score.voided without supersedes',
        'staff',
        _envelope(
          'score.voided',
          samplePayloads['score.voided']!,
          supersedes: false,
        ),
      ),
    )
    ..add(
      _case(
        'match.completed with supersedes',
        'staff',
        _envelope(
          'match.completed',
          samplePayloads['match.completed']!,
          supersedes: true,
        ),
      ),
    )
    ..add(
      _case(
        'paper without on_behalf',
        'staff',
        _envelope('score.entered', {
          ...entered,
          'reason_code': 'paper_card',
        }, source: 'paper'),
      ),
    )
    ..add(
      _case('paper without reason', 'staff', {
        ..._envelope('score.entered', entered, source: 'paper'),
        'on_behalf_of_person_id': _judge,
      }),
    )
    ..add(
      _case('on_behalf from device', 'staff', {
        ..._envelope('score.entered', entered),
        'on_behalf_of_person_id': _judge,
      }),
    )
    ..add(
      _case('paper entry valid', 'staff', {
        ..._envelope('score.entered', {
          ...entered,
          'reason_code': 'paper_card',
        }, source: 'paper'),
        'on_behalf_of_person_id': _judge,
      }),
    )
    ..add(
      _case(
        'match.completed from legacy import',
        'import',
        _envelope(
          'match.completed',
          samplePayloads['match.completed']!,
          source: 'legacy_import',
        ),
      ),
    )
    ..add(
      _case(
        'entry.status_changed from legacy import',
        'import',
        _envelope(
          'entry.status_changed',
          samplePayloads['entry.status_changed']!,
          source: 'legacy_import',
        ),
      ),
    )
    ..add(
      _case(
        'stage.validated from legacy import',
        'import',
        _envelope('stage.validated', const {}, source: 'legacy_import'),
      ),
    )
    ..add(
      _case(
        'tie.resolved draw from legacy import',
        'import',
        _envelope('tie.resolved', {
          'groups': [
            {
              ...((samplePayloads['tie.resolved']!['groups']! as List).first
                  as Map<String, Object?>),
              'method': 'draw',
              'draw_entropy': 'ab',
            },
          ],
        }, source: 'legacy_import'),
      ),
    )
    // Без client_recorded_at (отказ только БД) и с нарушением ядра: триггер
    // обязан ответить причиной ядра, а не client_recorded_at_required.
    ..add(
      _case(
        'legacy without client_recorded_at with supersedes',
        'import',
        _envelope(
          'score.entered',
          entered,
          source: 'legacy_import',
          supersedes: true,
          recordedAt: false,
        ),
      ),
    )
    ..add(
      _case('legacy without client_recorded_at with on_behalf', 'import', {
        ..._envelope(
          'score.entered',
          entered,
          source: 'legacy_import',
          recordedAt: false,
        ),
        'on_behalf_of_person_id': _judge,
      }),
    );
  for (final type in types.where((t) => eventCatalog[t]!.legacyOnly)) {
    cases.add(
      _case(
        '$type from device',
        'staff',
        _envelope(type, samplePayloads[type]!, source: 'device'),
      ),
    );
  }
  return cases;
}

String conformanceTestSql() {
  final cases = conformanceCases();
  final out = StringBuffer()
    ..write(generatedHeader)
    ..write('begin;\n')
    ..write(r'\ir ../_support/helpers.psql')
    ..write('\n')
    ..write('select plan(${cases.length});\n')
    ..write(r"do $$ begin perform tests.put('core_reasons', ")
    ..write(sqlText(canonicalJson(coreReasonCodes)))
    ..write(r'); perform tests.conformance_setup(); end $$;')
    ..write('\n');
  for (final c in cases) {
    out.write(
      'select tests.conformance(${sqlText(c.name)}, ${sqlText(c.actor)}, '
      '${sqlJsonb(c.envelope)}, '
      '${c.expected.isEmpty ? "'{}'::text[]" : sqlTextArray(c.expected)});\n',
    );
  }
  out
    ..write('select * from finish();\n')
    ..write('rollback;\n');
  return out.toString();
}
