### Task 23: Конкурентность и сверка каталога на живой БД (`server/db_it`)

**Files:**
- Create: `server/db_it/dart_test.yaml`
- Create: `server/db_it/test/support/db.dart`
- Create: `server/db_it/test/concurrency_test.dart`
- Create: `server/db_it/test/catalog_parity_test.dart`

**Interfaces:**
- Consumes:
  - `supabase/tests/_support/helpers.psql`: схема `tests`, `tests.world`, `tests.force_start`, `tests.match_id`, `tests.person_of`;
  - `public.submit_events`;
  - из ядра: `exportPayloadSchemas`, `eventTypeRules`, `Permission`, `canonicalJson`.
- Produces (только тесты):
  - `open()`, `installHelpers(c)`, `dropHelpers(c)`, `newWorld(admin)`, `actAs(c, user)`, `submit(c, event)`, `ev(world, type, stage, payload)`, `uuid()`;
  - подключение: `NYSANA_DB_HOST` (по умолчанию `127.0.0.1`), `NYSANA_DB_PORT` (`54322`), `NYSANA_DB_PASSWORD` (`postgres`).

Данные этих тестов фиксируются (коммитятся) в локальной БД: так конкурентность видна между соединениями. Журнал только дописывается, поэтому каждый тест создаёт свой турнир (`tests.world`), а схема помощников удаляется в `tearDownAll`. Файлы тестов идут последовательно (`concurrency: 1`): все они пересоздают схему `tests`.

- [ ] **Step 1: Помощники**

`server/db_it/dart_test.yaml`:

```yaml
concurrency: 1
timeout: 2x
```

`server/db_it/test/support/db.dart`:

```dart
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:postgres/postgres.dart';

final _rnd = Random.secure();

/// Случайный uuid v4 для event_id.
String uuid() {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

Future<Connection> open() => Connection.open(
  Endpoint(
    host: Platform.environment['NYSANA_DB_HOST'] ?? '127.0.0.1',
    port: int.parse(Platform.environment['NYSANA_DB_PORT'] ?? '54322'),
    database: 'postgres',
    username: 'postgres',
    password: Platform.environment['NYSANA_DB_PASSWORD'] ?? 'postgres',
  ),
  settings: const ConnectionSettings(sslMode: SslMode.disable),
);

Future<void> installHelpers(Connection c) async {
  final sql = File(
    '../../supabase/tests/_support/helpers.psql',
  ).readAsStringSync();
  await c.execute(sql, queryMode: QueryMode.simple);
}

Future<void> dropHelpers(Connection c) async {
  await c.execute('drop schema if exists tests cascade');
}

final class World {
  World(this.ids);
  final Map<String, Object?> ids;
  String id(String key) => ids[key]! as String;
}

Future<World> newWorld(Connection admin) async {
  final r = await admin.execute("select tests.world('it')::text");
  return World(jsonDecode(r.first.first! as String) as Map<String, Object?>);
}

/// Сессия от имени пользователя: claims на уровне сессии и роль authenticated.
Future<void> actAs(Connection c, String user) async {
  await c.execute('reset role');
  await c.execute(
    Sql.named("select set_config('request.jwt.claims', @c, false)"),
    parameters: {
      'c': jsonEncode({'sub': user, 'role': 'authenticated', 'session_id': user}),
    },
  );
  await c.execute('set role authenticated');
}

Future<Map<String, Object?>> submit(
  Connection c,
  Map<String, Object?> event,
) async {
  final r = await c.execute(
    Sql.named('select public.submit_events(@b::jsonb)::text'),
    parameters: {
      'b': jsonEncode([event]),
    },
  );
  final list = jsonDecode(r.first.first! as String) as List<Object?>;
  return list.first! as Map<String, Object?>;
}

Map<String, Object?> ev(
  World w,
  String type,
  String stage,
  Map<String, Object?> payload,
) => {
  'event_id': uuid(),
  'tournament_id': w.id('t'),
  'stage_id': w.id(stage),
  'type': type,
  'source': 'device',
  'payload': payload,
};

Map<String, Object?> endScore(String entry, int end) => {
  'subject': {'subject': 'end', 'entry_id': entry, 'end': end},
  'value': {'kind': 'total', 'total': 5},
};

Map<String, Object?> endSubject(String entry, int end) => {
  'subject': {'subject': 'end', 'entry_id': entry, 'end': end},
};
```

- [ ] **Step 2: Тесты конкурентности**

`server/db_it/test/concurrency_test.dart`:

```dart
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

/// Запускает запрос и сообщает, завершился ли он к моменту проверки.
final class Pending<T> {
  Pending(this.future) {
    future.then((_) => done = true, onError: (Object _) => done = true);
  }
  final Future<T> future;
  bool done = false;
}

Future<void> pause() => Future<void>.delayed(const Duration(milliseconds: 400));

void main() {
  late Connection admin;
  late Connection a;
  late Connection b;

  setUpAll(() async {
    admin = await open();
    await installHelpers(admin);
  });
  tearDownAll(() async {
    await dropHelpers(admin);
    await admin.close();
  });
  setUp(() async {
    a = await open();
    b = await open();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  /// Мир с начатой квалификацией, отправленным подходом e1, закрытыми окнами
  /// протеста и свежей проекцией этапа (как после прохода воркера).
  Future<(World, String)> freshStage() async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(a, w.id('u_j1'));
    final entered = ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1));
    await submit(a, entered);
    await submit(a, ev(w, 'score.submitted', 's1', endSubject(w.id('e1'), 1)));
    await admin.execute(
      Sql.named('''
        update public.result_unit_side s set protest_deadline = now() - interval '1 minute'
        from public.result_unit u where u.id = s.unit_id and u.stage_id = @s::uuid'''),
      parameters: {'s': w.id('s1')},
    );
    await admin.execute(
      Sql.named('''
        insert into public.proj_stage_status (stage_id, tournament_id, cursor_tx, cursor_seq,
          computed_at_stage_event_no, flags, computed_at_seq, core_version)
        select @s::uuid, @t::uuid, l.tx_id, l.seq, 0, '{}', l.seq, 'it'
        from public.event_log l where l.stage_id = @s::uuid
        order by l.tx_id desc, l.seq desc limit 1'''),
      parameters: {'s': w.id('s1'), 't': w.id('t')},
    );
    return (w, entered['event_id']! as String);
  }

  Map<String, Object?> correction(World w, String target) => {
    ...ev(w, 'score.corrected', 's1', {
      'value': {'kind': 'total', 'total': 4},
      'reason_code': 'typo',
    }),
    'supersedes_event_id': target,
  };

  test('validation first: the concurrent correction waits and is rejected', () async {
    final (w, target) = await freshStage();
    await actAs(a, w.id('u_hj'));
    await actAs(b, w.id('u_hj'));
    await a.execute('begin');
    expect((await submit(a, ev(w, 'stage.validated', 's1', {})))['status'], 'accepted');
    final corr = Pending(submit(b, correction(w, target)));
    await pause();
    expect(corr.done, isFalse, reason: 'correction waits for the stage lock');
    await a.execute('commit');
    final r = await corr.future;
    expect('${r['status']}:${r['reason']}', 'rejected:stage_not_open');
  });

  test('correction first: the concurrent validation waits and is not fresh', () async {
    final (w, target) = await freshStage();
    await actAs(a, w.id('u_hj'));
    await actAs(b, w.id('u_hj'));
    await b.execute('begin');
    expect((await submit(b, correction(w, target)))['status'], 'accepted');
    final val = Pending(submit(a, ev(w, 'stage.validated', 's1', {})));
    await pause();
    expect(val.done, isFalse, reason: 'validation waits for the correction to commit');
    await b.execute('commit');
    final r = await val.future;
    expect('${r['status']}:${r['reason']}', 'rejected:not_fresh');
  });

  test('scoring different units does not block', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(a, w.id('u_j1'));
    await actAs(b, w.id('u_j2'));
    await b.execute("set lock_timeout = '500ms'");
    await a.execute('begin');
    await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1)));
    final r = await submit(b, ev(w, 'score.entered', 's1', endScore(w.id('e3'), 1)));
    expect(r['status'], 'accepted');
    await a.execute('commit');
  });

  test('lock timeout answers retry and stores nothing; the retry passes', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(b, w.id('u_j1'));
    await b.execute("set lock_timeout = '200ms'");
    await admin.execute('begin');
    await admin.execute(
      Sql.named('select 1 from public.stage where id = @s::uuid for update'),
      parameters: {'s': w.id('s1')},
    );
    final event = ev(w, 'score.entered', 's1', endScore(w.id('e1'), 1));
    final r = await submit(b, event);
    expect('${r['status']}:${r['reason']}', 'retry:lock_timeout');
    await admin.execute('rollback');
    final stored = await admin.execute(
      Sql.named('select count(*) from public.event_log where event_id = @e::uuid'),
      parameters: {'e': event['event_id']},
    );
    expect(stored.first.first, 0);
    expect((await submit(b, event))['status'], 'accepted');
  });

  test('unit_event_no has no holes after a rollback and no duplicates under contention', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s1')},
    );
    await actAs(a, w.id('u_j1'));
    await actAs(b, w.id('u_j1'));
    await a.execute('begin');
    await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
    await a.execute('rollback');
    await submit(b, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
    await a.execute('begin');
    await submit(a, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3)));
    final second = Pending(
      submit(b, ev(w, 'score.entered', 's1', endScore(w.id('e2'), 3))),
    );
    await pause();
    expect(second.done, isFalse);
    await a.execute('commit');
    expect((await second.future)['status'], 'accepted');
    final nos = await admin.execute(
      Sql.named('''
        select array_agg(l.unit_event_no order by l.unit_event_no)::text
        from public.event_log l join public.result_unit u on u.id = l.unit_id
        where u.stage_id = @s::uuid and u.entry_id = @e::uuid and u.seq = 3'''),
      parameters: {'s': w.id('s1'), 'e': w.id('e2')},
    );
    expect(nos.first.first, '{1,2,3}');
  });

  // Review Focus 5: два судьи на двух сторонах одного раунда
  test('two judges on two sides of one round serialize without losing counters', () async {
    final w = await newWorld(admin);
    await admin.execute(
      Sql.named('''
        update public.target_assignment set target_no = 2, position = 'C'
        where entry_id = @e::uuid and stage_id = @s::uuid'''),
      parameters: {'e': w.id('e4'), 's': w.id('s2')},
    );
    await admin.execute(
      Sql.named('select tests.force_start(@s::uuid)'),
      parameters: {'s': w.id('s2')},
    );
    final m = (await admin.execute(
      Sql.named("select tests.match_id(@s::uuid, 'main', 1, 1)::text"),
      parameters: {'s': w.id('s2')},
    )).first.first! as String;
    Map<String, Object?> side(int s, String entry) => ev(w, 'score.entered', 's2', {
      'subject': {'subject': 'round', 'match_id': m, 'round': 1, 'side': s, 'entry_id': entry},
      'value': {'kind': 'total', 'total': 9},
    });
    await actAs(a, w.id('u_j1'));
    await actAs(b, w.id('u_j2'));
    await a.execute('begin');
    expect((await submit(a, side(1, w.id('e1'))))['status'], 'accepted');
    final other = Pending(submit(b, side(2, w.id('e4'))));
    await pause();
    await a.execute('commit');
    expect((await other.future)['status'], 'accepted');
    final nos = await admin.execute(
      Sql.named('''
        select array_agg(l.side || ':' || l.unit_event_no order by l.unit_event_no)::text
        from public.event_log l join public.result_unit u on u.id = l.unit_id
        where u.match_id = @m::uuid and u.kind = 'round' '''),
      parameters: {'m': m},
    );
    expect(nos.first.first, '{1:1,2:2}');
  });

  /// Устройство хронометриста с истёкшей арендой: его события — в карантин.
  Future<(String, String)> expiredLease(World w) async {
    final d = (await admin.execute(
      Sql.named('select tests.device(@u::uuid)::text'),
      parameters: {'u': w.id('u_time')},
    )).first.first! as String;
    final l = (await admin.execute(
      Sql.named('''
        select tests.lease(@u::uuid, @d::uuid,
          jsonb_build_object('disciplines', jsonb_build_array(@td::text)),
          '30 seconds', 'it')::text'''),
      parameters: {'u': w.id('u_time'), 'd': d, 'td': w.id('td')},
    )).first.first! as String;
    return (d, l);
  }

  Future<String> quarantinedTimer(
    Connection c,
    World w,
    (String, String) dl,
    String stage,
    int seq,
  ) async {
    final e = {
      ...ev(w, 'timer.stopped', stage, {}),
      'device_id': dl.$1,
      'lease_id': dl.$2,
      'client_seq': seq,
    };
    final r = await submit(c, e);
    expect('${r['status']}:${r['reason']}', 'quarantined:lease_expired');
    return e['event_id']! as String;
  }

  Map<String, Object?> resolve(World w, List<String> ids) => {
    'event_id': uuid(),
    'tournament_id': w.id('t'),
    'type': 'quarantine.resolved',
    'source': 'device',
    'payload': {'outcome': 'accept', 'event_ids': ids},
  };

  Future<int> outcomes(List<String> ids) async {
    final r = await admin.execute(
      Sql.named('''
        select count(*)::int from public.quarantine_outcome
        where event_id = any (@ids::uuid[])'''),
      parameters: {'ids': ids},
    );
    return r.first.first! as int;
  }

  test('two overlapping bulk resolutions lock stages in stage_id order and resolve each event once', () async {
    final w = await newWorld(admin);
    final dl = await expiredLease(w);
    await actAs(a, w.id('u_time'));
    final q1 = await quarantinedTimer(a, w, dl, 's1', 1);
    final q2 = await quarantinedTimer(a, w, dl, 's2', 2);
    final q3 = await quarantinedTimer(a, w, dl, 's1', 3);
    final q4 = await quarantinedTimer(a, w, dl, 's2', 4);
    await actAs(a, w.id('u_hj'));
    await actAs(b, w.id('u_hj'));
    await a.execute('begin');
    // Порядок в запросе обратный порядку этапов: блокировки всё равно по stage_id.
    expect((await submit(a, resolve(w, [q2, q1])))['status'], 'accepted');
    final other = Pending(submit(b, resolve(w, [q4, q1, q3])));
    await pause();
    expect(other.done, isFalse, reason: 'the second resolution waits for the stage locks');
    await a.execute('commit');
    final r = await other.future;
    expect(r['status'], 'accepted', reason: 'no deadlock: $r');
    expect(await outcomes([q1, q2, q3, q4]), 4, reason: 'every event resolved exactly once');
  });

  Future<(World, String)> validatedWithQuarantine() async {
    final (w, _) = await freshStage();
    await actAs(a, w.id('u_hj'));
    expect((await submit(a, ev(w, 'stage.validated', 's1', {})))['status'], 'accepted');
    final dl = await expiredLease(w);
    await actAs(a, w.id('u_time'));
    final q = await quarantinedTimer(a, w, dl, 's1', 1);
    return (w, q);
  }

  Future<String> lifecycle(World w) async => (await admin.execute(
    Sql.named('select lifecycle::text from public.stage where id = @s::uuid'),
    parameters: {'s': w.id('s1')},
  )).first.first! as String;

  test('resolution first: certification waits and does not pass over the quarantined event', () async {
    final (w, q) = await validatedWithQuarantine();
    await actAs(a, w.id('u_hj'));
    await actAs(b, w.id('u_td'));
    await a.execute('begin');
    expect((await submit(a, resolve(w, [q])))['status'], 'accepted');
    final cert = Pending(submit(b, ev(w, 'stage.certified', 's1', {})));
    await pause();
    expect(cert.done, isFalse, reason: 'certification waits for the resolution');
    await a.execute('commit');
    final r = await cert.future;
    expect('${r['status']}:${r['reason']}', 'rejected:not_fresh');
    expect(await lifecycle(w), 'validated');
  });

  test('certification first: it is refused, the resolution waits and then passes', () async {
    final (w, q) = await validatedWithQuarantine();
    await actAs(a, w.id('u_hj'));
    await actAs(b, w.id('u_td'));
    await b.execute('begin');
    final cert = await submit(b, ev(w, 'stage.certified', 's1', {}));
    expect('${cert['status']}:${cert['reason']}', 'rejected:not_fresh');
    final res = Pending(submit(a, resolve(w, [q])));
    await pause();
    expect(res.done, isFalse, reason: 'the resolution waits for the stage lock');
    await b.execute('commit');
    expect((await res.future)['status'], 'accepted');
    expect(await outcomes([q]), 1);
    expect(await lifecycle(w), 'validated');
  });
}
```

- [ ] **Step 3: Сверка каталога**

`server/db_it/test/catalog_parity_test.dart`:

```dart
import 'dart:convert';

import 'package:nysana_core/nysana_core.dart';
import 'package:postgres/postgres.dart';
import 'package:test/test.dart';

import 'support/db.dart';

void main() {
  late Connection c;
  setUpAll(() async => c = await open());
  tearDownAll(() async => c.close());

  test('event_payload_schema in the database equals the core export', () async {
    final rows = await c.execute(
      'select type, version, schema::text, enabled_in_v1, legacy_only '
      'from public.event_payload_schema',
    );
    final db = {
      for (final r in rows)
        r[0]! as String: {
          'version': r[1],
          'schema': jsonDecode(r[2]! as String),
          'enabled_in_v1': r[3],
          'legacy_only': r[4],
        },
    };
    expect(canonicalJson(db), canonicalJson(exportPayloadSchemas()));
  });

  test('event_type_rule in the database equals the core rules', () async {
    final rows = await c.execute(
      'select type, permission::text, alt_permission::text, lock_class, level '
      'from public.event_type_rule',
    );
    final db = {
      for (final r in rows)
        r[0]! as String: [r[1], r[2], r[3], r[4]],
    };
    final core = {
      for (final e in eventTypeRules.entries)
        e.key: [
          e.value.permission?.wire,
          e.value.altPermission?.wire,
          e.value.lock.wire,
          e.value.level.wire,
        ],
    };
    expect(canonicalJson(db), canonicalJson(core));
  });

  test('permission enum equals the core Permission', () async {
    final r = await c.execute('select enum_range(null::public.permission)::text[]');
    expect(r.first.first, Permission.values.map((p) => p.wire).toList());
  });
}
```

- [ ] **Step 4: Прогон**

Run: `npx supabase db reset && cd server/db_it && dart pub get && dart analyze --fatal-infos && dart test`
Expected: все тесты PASS (метки миграций, конкурентность 9, сверка каталога 3).

Если тест конкурентности падает, расходится поведение базы, а не тест: разберите причину через superpowers:systematic-debugging, прежде чем что-то менять. Тесты фиксируют требование дополнения §10.2 и Review Focus 5.

- [ ] **Step 5: Commit**

```bash
git add server/db_it
git commit -m "test(db): concurrency of ingest locks and counters, catalog parity with the core

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
