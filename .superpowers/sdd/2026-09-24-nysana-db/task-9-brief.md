### Task 9: Содержимое события (шаги 8–11) и случаи соответствия с ядром

**Files:**
- Create: `supabase/migrations/20260924000900_ingest_content.sql`
- Create: `supabase/tests/ingest_content.test.sql`
- Create: `packages/core/lib/src/export/samples.dart`
- Create: `packages/core/lib/src/export/conformance_sql.dart`
- Create: `packages/core/test/export/conformance_test.dart`
- Modify: `packages/core/tool/export_sql.dart`, `packages/core/test/export/generated_files_test.dart`
- Create (генерируется): `supabase/tests/generated/conformance.test.sql`
- Modify: `supabase/tests/_support/helpers.psql`

**Interfaces:**
- Consumes: заглушка `nysana_private.ingest_content(e public.event_log) returns text` (задача 8), `event_payload_schema` (задачи 5–6), `validateEvent`, `eventCatalog`, `sqlText`, `sqlJsonb`, `sqlTextArray`, `generatedHeader`.
- Produces:
  - настоящая `ingest_content` — коды из строки «8–11» таблицы причин;
  - в ядре:
    - `const Map<String, Map<String, Object?>> samplePayloads` — по корректному `payload` на каждый тип каталога;
    - `const List<String> coreReasonCodes`;
    - `final class ConformanceCase { String name; String actor; Map<String, Object?> envelope; List<String> expected; }` (`actor`: `staff` | `import`);
    - `List<ConformanceCase> conformanceCases()`;
    - `const conformanceTestFile`, `String conformanceTestSql()`;
  - помощники `tests.conformance_setup()`, `tests.conformance(p_name text, p_actor text, p_env jsonb, p_expected text[]) returns text`.

Правило соответствия (дополнение §3):
- ядро вернуло `EventOk` ⇒ причина триггера не входит в `coreReasonCodes`;
- ядро вернуло `EventInvalid(reasons)` ⇒ триггер ответил `rejected` с причиной из `reasons`.

Ошибки схемы в ядре — строки, начинающиеся с `$`; они отображаются в `payload_schema`, а `$: unknown event type …` — в `unknown_type`.

- [ ] **Step 1: Write the failing core test**

`packages/core/test/export/conformance_test.dart`:

```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:nysana_core/src/export/conformance_sql.dart';
import 'package:nysana_core/src/export/samples.dart';
import 'package:test/test.dart';

void main() {
  test('every catalog type has a sample payload that validates', () {
    expect(samplePayloads.keys.toSet(), eventCatalog.keys.toSet());
    for (final e in samplePayloads.entries) {
      expect(validatePayload(e.key, e.value), isEmpty, reason: e.key);
    }
  });

  test('every type has a valid, an extra-field and (if non-empty) a wrong-type case', () {
    final names = conformanceCases().map((c) => c.name).toSet();
    for (final t in eventCatalog.keys) {
      expect(names, contains('$t valid'));
      expect(names, contains('$t extra field'));
    }
  });

  test('valid cases are accepted by the core, except features after v1', () {
    for (final c in conformanceCases().where((c) => c.name.endsWith(' valid'))) {
      final type = c.envelope['type']! as String;
      expect(
        c.expected,
        eventCatalog[type]!.enabledInV1 ? isEmpty : ['not_enabled_in_v1'],
        reason: c.name,
      );
    }
  });

  test('expected reasons are only core codes', () {
    for (final c in conformanceCases()) {
      for (final r in c.expected) {
        expect(coreReasonCodes, contains(r), reason: '${c.name}: $r');
      }
    }
  });

  test('cross-cutting cases', () {
    final byName = {for (final c in conformanceCases()) c.name: c};
    expect(byName['unknown type']!.expected, ['unknown_type']);
    expect(byName['score.voided without supersedes']!.expected, ['supersedes_required']);
    expect(byName['match.completed with supersedes']!.expected, ['supersedes_not_allowed']);
    expect(byName['paper without on_behalf']!.expected, ['paper_requires_on_behalf_of']);
    expect(byName['paper without reason']!.expected, ['paper_requires_reason']);
    expect(byName['on_behalf from device']!.expected, ['on_behalf_requires_paper']);
    expect(byName['paper entry valid']!.expected, isEmpty);
    expect(byName['stage.validated from legacy import']!.expected,
        ['not_allowed_for_legacy_import']);
    expect(byName['tie.resolved draw from legacy import']!.expected,
        ['draw_not_allowed_for_legacy_import']);
    expect(byName['match.legacy_result from device']!.expected, ['legacy_only']);
    expect(byName['appeal.filed valid']!.expected, ['not_enabled_in_v1']);
  });
}
```

В `packages/core/test/export/generated_files_test.dart` добавить импорт `package:nysana_core/src/export/conformance_sql.dart` и тест:

```dart
  test('conformance pgTAP test is up to date (dart run tool/export_sql.dart)', () {
    expect(_read(conformanceTestFile), conformanceTestSql());
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `cd packages/core && dart test test/export/conformance_test.dart`
Expected: FAIL — не найден `src/export/conformance_sql.dart`.

- [ ] **Step 3: Implement the core side**

`packages/core/lib/src/export/samples.dart`:

```dart
/// Корректный payload на каждый тип каталога — основа случаев
/// соответствия триггера и ядра (дополнение §3). Только uuid и коды.
const _e1 = '00000000-0000-7000-8000-00000000e001';
const _e2 = '00000000-0000-7000-8000-00000000e002';
const _m1 = '00000000-0000-7000-8000-00000000a001';
const _p1 = '00000000-0000-7000-8000-00000000c001';
const _a1 = '00000000-0000-7000-8000-00000000c002';
const _td = '00000000-0000-7000-8000-00000000d001';
const _end = {'subject': 'end', 'entry_id': _e1, 'end': 1};

const Map<String, Map<String, Object?>> samplePayloads = {
  'score.entered': {
    'subject': _end,
    'value': {
      'kind': 'arrows',
      'arrows': [1, 0, 1],
    },
  },
  'score.submitted': {'subject': _end},
  'score.corrected': {
    'value': {'kind': 'total', 'total': 5},
    'reason_code': 'typo',
  },
  'score.voided': {'reason_code': 'typo'},
  'match.completed': {'match_id': _m1},
  'shootoff.measured': {
    'match_id': _m1,
    'side': 1,
    'entry_id': _e1,
    'distance_mm': 12,
  },
  'shootoff.judged': {
    'match_id': _m1,
    'winner_side': 2,
    'reason_code': 'judge_call',
  },
  'confirmation.recorded': {'subject': _end, 'outcome': 'accepted'},
  'protest.filed': {'protest_id': _p1, 'subject': _end},
  'protest.decision_signed': {'protest_id': _p1, 'outcome': 'upheld'},
  'appeal.filed': {'appeal_id': _a1, 'protest_id': _p1},
  'appeal.decided': {'appeal_id': _a1, 'outcome': 'rejected'},
  'tie.resolved': {
    'groups': [
      {
        'group_key': 'tb:0,1',
        'members': [_e1, _e2],
        'order': [_e2, _e1],
        'method': 'protocol',
        'reason_code': 'protocol',
      },
    ],
  },
  'entry.status_changed': {
    'entry_id': _e1,
    'status': 'dns',
    'reason_code': 'no_show',
  },
  'target.reassigned': {'entry_id': _e1, 'target_no': 3, 'position': 'A'},
  'seed.swapped': {'seed_a': 1, 'seed_b': 2, 'reason_code': 'error'},
  'bracket.override': {
    'match_id': _m1,
    'side': 1,
    'entry_id': _e1,
    'reason_code': 'error',
  },
  'stage.started': {
    'entries': [
      {'entry_id': _e1, 'target_no': 1, 'position': 'A'},
    ],
  },
  'stage.scoring_closed': {},
  'stage.validated': {},
  'stage.certified': {},
  'stage.published': {},
  'certification.revoked': {'reason_code': 'protest'},
  'stage.protest_window_changed': {
    'duration_s': 1800,
    'anchor': 'match_completed',
  },
  'rules.approve': {
    'tournament_discipline_id': _td,
    'rules_hash':
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  },
  'rules.reapproval_signed': {
    'tournament_discipline_id': _td,
    'from_version': 1,
    'to_version': 2,
    'reason_code': 'bugfix',
  },
  'quarantine.resolved': {
    'outcome': 'accept',
    'event_ids': [_p1],
  },
  'timer.started': {'phase': 'end_1', 'duration_s': 180},
  'timer.paused': {'remaining_ms': 1000},
  'timer.stopped': {},
  'stage.legacy_certified': {},
  'match.legacy_result': {'match_id': _m1, 'winner_entry_id': _e1},
  'protest.legacy_decided': {'protest_id': _p1, 'outcome': 'upheld'},
};
```

`packages/core/lib/src/export/conformance_sql.dart`:

```dart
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
}) {
  final legacy = eventCatalog[type]?.legacyOnly ?? false;
  final src = source ?? (legacy ? 'legacy_import' : 'device');
  final needsTarget =
      supersedes ?? (type == 'score.corrected' || type == 'score.voided');
  return {
    'type': type,
    'payload': payload,
    'source': src,
    if (src == 'legacy_import') 'client_recorded_at': _legacyAt,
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
    ..add(_case('unknown type', 'staff', {
      'type': 'no.such_type',
      'payload': <String, Object?>{},
      'source': 'device',
    }))
    ..add(_case(
      'score.voided without supersedes',
      'staff',
      _envelope('score.voided', samplePayloads['score.voided']!, supersedes: false),
    ))
    ..add(_case(
      'match.completed with supersedes',
      'staff',
      _envelope('match.completed', samplePayloads['match.completed']!, supersedes: true),
    ))
    ..add(_case(
      'paper without on_behalf',
      'staff',
      _envelope('score.entered', {...entered, 'reason_code': 'paper_card'}, source: 'paper'),
    ))
    ..add(_case('paper without reason', 'staff', {
      ..._envelope('score.entered', entered, source: 'paper'),
      'on_behalf_of_person_id': _judge,
    }))
    ..add(_case('on_behalf from device', 'staff', {
      ..._envelope('score.entered', entered),
      'on_behalf_of_person_id': _judge,
    }))
    ..add(_case('paper entry valid', 'staff', {
      ..._envelope('score.entered', {...entered, 'reason_code': 'paper_card'},
          source: 'paper'),
      'on_behalf_of_person_id': _judge,
    }))
    ..add(_case(
      'stage.validated from legacy import',
      'import',
      _envelope('stage.validated', const {}, source: 'legacy_import'),
    ))
    ..add(_case(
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
    ));
  for (final type in types.where((t) => eventCatalog[t]!.legacyOnly)) {
    cases.add(_case(
      '$type from device',
      'staff',
      _envelope(type, samplePayloads[type]!, source: 'device'),
    ));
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
```

`packages/core/tool/export_sql.dart` — добавить импорт `package:nysana_core/src/export/conformance_sql.dart` и строку после записи каталога:

```dart
  write(conformanceTestFile, conformanceTestSql());
```

- [ ] **Step 4: Помощники pgTAP для соответствия**

Дописать в `supabase/tests/_support/helpers.psql`:

```sql
-- Случаи соответствия (генерирует ядро): staff — главный судья мира conf,
-- import — роль nysana_import в турнире импорта imp.
create function tests.conformance_setup() returns void
language plpgsql as $$
begin
  perform tests.world('conf');
  perform tests.world('imp');
  update public.tournament
  set import_owned = true, settings = settings || '{"import_mode": true}'
  where id = tests.wid('t', 'imp');
end $$;

create function tests.conformance(p_name text, p_actor text, p_env jsonb,
                                  p_expected text[])
returns text language plpgsql as $$
declare
  v_world text := case when p_actor = 'import' then 'imp' else 'conf' end;
  v_core text[] := array(select jsonb_array_elements_text(tests.val('core_reasons')::jsonb));
  v_res jsonb;
  v_reason text;
  v_ok boolean;
begin
  perform tests.login(tests.wid('u_hj', v_world));
  if p_actor = 'import' then
    set local role nysana_import;
  else
    set local role authenticated;
  end if;
  v_res := tests.submit(jsonb_build_object(
    'event_id', gen_random_uuid(), 'tournament_id', tests.wid('t', v_world)) || p_env);
  reset role;
  v_reason := v_res ->> 'reason';
  if cardinality(p_expected) = 0 then
    v_ok := v_reason is null or not (v_reason = any (v_core));
  else
    v_ok := v_res ->> 'status' = 'rejected' and v_reason = any (p_expected);
  end if;
  return ok(v_ok, p_name || ' (core: ' || coalesce(nullif(array_to_string(p_expected, ','), ''), 'ok')
    || '; trigger: ' || (v_res ->> 'status') || coalesce(':' || v_reason, '') || ')');
end $$;
```

(Описание теста включает фактический ответ триггера: при расхождении он виден прямо в выводе pg_prove.)

- [ ] **Step 5: Сгенерировать файл и убедиться, что pgTAP падает**

Run: `cd packages/core && dart run tool/export_sql.dart && dart format . && dart analyze --fatal-infos && dart test -p vm,chrome`
Expected: PASS (ядро).

Run (корень): `npx supabase db reset && npx supabase test db supabase/tests/generated/conformance.test.sql`
Expected: FAIL — случаи с ожидаемыми причинами (`… extra field`, `unknown type`, …) не проходят: заглушка `ingest_content` ничего не отклоняет.

- [ ] **Step 6: Ручные тесты содержимого**

`supabase/tests/ingest_content.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(5);

do $$ begin perform tests.world(); perform tests.login(tests.wid('u_hj')); end $$;
set local role authenticated;
select is(tests.sub(tests.ev('stage.validated', '{"x": 1}',
    jsonb_build_object('stage_id', tests.wid('s1')))),
  'rejected:payload_schema', 'extra field is refused by pg_jsonschema');
select is(tests.sub(tests.ev('appeal.filed',
    '{"appeal_id": "00000000-0000-7000-8000-000000000001",
      "protest_id": "00000000-0000-7000-8000-000000000002"}')),
  'rejected:not_enabled_in_v1', 'appeals are off in v1');
do $$
begin
  perform tests.put('bad', tests.ev('no.such_type')::text);
  perform tests.submit(tests.val('bad')::jsonb);
end $$;
reset role;
select is(
  (select ingest_status::text || ':' || ingest_reason from public.event_log
    where event_id = (tests.val('bad')::jsonb ->> 'event_id')::uuid),
  'rejected:unknown_type', 'content rejections are stored with their reason');

update public.tournament set import_owned = true,
  settings = settings || '{"import_mode": true}' where id = tests.wid('t');
set local role nysana_import;
select is(tests.sub(tests.ev('stage.legacy_certified', '{}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import'))),
  'rejected:client_recorded_at_required', 'legacy events need the old system time');
select is(tests.sub(tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import',
                       'client_recorded_at', '2026-09-11T10:00:00Z'))),
  'rejected:not_allowed_for_legacy_import', 'import writes only its allowed types');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 7: Миграция**

`supabase/migrations/20260924000900_ingest_content.sql`:

```sql
-- nysana:migration expand
-- Шаги 8–11: тип, срез v1, схема payload, проверки validateEvent без БД
-- (дополнение §6.2; соответствие с ядром — generated/conformance.test.sql).

create or replace function nysana_private.ingest_content(e public.event_log) returns text
language plpgsql stable security definer set search_path = '' as $$
declare s public.event_payload_schema;
begin
  select * into s from public.event_payload_schema p where p.type = e.type;
  if not found then
    return 'unknown_type';
  end if;
  if not s.enabled_in_v1 then
    return 'not_enabled_in_v1';
  end if;
  if not extensions.jsonb_matches_schema(s.schema::json, e.payload) then
    return 'payload_schema';
  end if;
  if s.legacy_only and e.source <> 'legacy_import' then
    return 'legacy_only';
  end if;
  if e.source = 'legacy_import' then
    if not s.legacy_import_allowed then
      return 'not_allowed_for_legacy_import';
    end if;
    if e.type = 'tie.resolved' and exists (
        select 1 from jsonb_array_elements(e.payload -> 'groups') g
        where g ->> 'method' = 'draw') then
      return 'draw_not_allowed_for_legacy_import';
    end if;
    if e.client_recorded_at is null then
      return 'client_recorded_at_required';
    end if;
  end if;
  if e.type in ('score.corrected', 'score.voided') then
    if e.supersedes_event_id is null then
      return 'supersedes_required';
    end if;
  elsif e.supersedes_event_id is not null then
    return 'supersedes_not_allowed';
  end if;
  if e.source = 'paper' and e.on_behalf_of_person_id is null then
    return 'paper_requires_on_behalf_of';
  end if;
  if e.source = 'paper' and not (e.payload ? 'reason_code') then
    return 'paper_requires_reason';
  end if;
  if e.on_behalf_of_person_id is not null and e.source <> 'paper' then
    return 'on_behalf_requires_paper';
  end if;
  return null;
end $$;
```

- [ ] **Step 8: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`, в том числе все случаи `generated/conformance.test.sql` и `ingest_identity.test.sql` (без изменений).

- [ ] **Step 9: Commit**

```bash
git add packages/core supabase
git commit -m "feat(core,db): content checks in the ingest trigger and generated core conformance cases

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
