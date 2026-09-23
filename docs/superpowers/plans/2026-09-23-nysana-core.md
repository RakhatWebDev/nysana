# nysana_core Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Чистый Dart-пакет `nysana_core`. Он описывает события и их схемы, форматы и параметры, а также детерминированно сворачивает журнал событий этапа в итоги: квалификацию, сетку, итоговые места и командный зачёт. Объём — срез v1 спецификации.

**Architecture:** Пакет без ввода-вывода, времени и случайности. Состоит из пяти слоёв:
1. утилиты детерминизма: устойчивая сортировка, канонический JSON, SHA-256;
2. DSL описания полей, который и проверяет JSON, и генерирует JSON Schema;
3. каталог событий и форматы с параметрами;
4. свёртки этапов (квалификация, сетка), построенные поверх «книги значений» по субъектам;
5. агрегаты: итоговые места, командный зачёт.

Один и тот же код исполняют воркер (VM) и клиенты (VM, JS).

**Tech Stack:** Dart 3.10 (sealed classes, records, patterns), `package:crypto`, `package:test` (платформы vm и chrome), `package:lints`.

**Spec:** `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md` (утверждена, редакция 3). Исполнитель читает её §2.2, §2.5–2.8, §3.6, §3.9, §4, §8.1, §11.

## Global Constraints

- Пакет: `packages/core`, имя `nysana_core`, `environment.sdk: ^3.10.0`; единственная runtime-зависимость — `crypto`.
- Никаких `dart:io`, `dart:html`, `DateTime.now`, `Random`, `double` в `lib/` (§4.5). Время — только `Event.effectiveAtMs` (int).
- Подсчёт — только целые; все целые ≤ 2⁵³ (`checkedInt`).
- Сортировка в `lib/` — только `stableSorted` (никаких `List.sort` / `sort()`); порядок итерации — только упорядоченные коллекции (Dart `Map`/`Set` литералы — LinkedHash, это разрешено), никакого `hashCode` в логике.
- Все тесты проходят на `dart test -p vm,chrome`; тесты, читающие файлы (golden), помечены `@TestOn('vm')`.
- Имена JSON-полей — snake_case, совпадают с колонками БД из §3.6.
- Нет порядка «по фамилии» и нет countback в пресетах ALTYN ORDA (§4.3, §4.7).
- Функции «после v1» (§11) присутствуют в каталоге/параметрах, но отмечены `enabledInV1: false` / ошибкой `not_enabled_in_v1`: двойной ввод, апелляции, `match.sets`, Орта Азия.
- В тестах и фикстурах — никаких имён людей: только uuid-ключи и мишень/позиция.
- Коммиты — в репозиторий `C:\Users\rzhus\nysana`, сообщения на английском, с трейлером `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Равные суммы на границе и внутри топ-N** — пользователь ожидает, что посев не построится, пока все такие группы не разрешены `tie.resolved`, что изменение очков после решения делает его устаревшим, а не тихо переставляет посев, и что порядок, противоречащий записанному счёту перестрелки, не применяется. Тест — Task 8.
1a. **Снявшийся после квалификации** — ожидание: он остаётся в таблице со своим итогом, а в сетку проходит следующий. Тест — Task 8.
2. **Исправление матча после того, как следующий матч начался** — ожидание: участник следующего матча не меняется сам, появляется `bracket_conflict`. Тест — Task 11.
3. **Отсутствующие участники в сетке** (меньше 32 заявок, dns/dsq посреди сетки, двойное отсутствие, ещё не сыгранный матч-источник) — ожидание: bye/walkover проводят оставшегося, пустой слот не ломает следующий раунд, а несыгранный источник не превращается в bye. Тесты — Task 10 и Task 11.
4. **Порядок событий разных единиц** — ожидание: итог не зависит от того, в каком порядке закоммитились события разных мишеней; дубликат события ничего не меняет. Тест — Task 15.
5. **Мусор в `payload`** (лишнее поле, стрела «2» при `[0,1]`, стрел больше, чем в подходе, `double`) — ожидание: схема отклоняет, а если значение дошло до свёртки — флаг `invalid_value`, не падение. Тесты — Task 4 и Task 7.

---

## File Structure

```
nysana/
  .gitignore
  README.md
  packages/core/
    pubspec.yaml
    analysis_options.yaml
    dart_test.yaml
    lib/nysana_core.dart                     публичные экспорты
    lib/src/util/stable_sort.dart            stableSorted, compareIntLists
    lib/src/util/safe_int.dart               checkedInt, maxSafeInt
    lib/src/util/canonical_json.dart         canonicalJson, digestOf
    lib/src/schema/field_spec.dart           DSL полей: validate + toJsonSchema
    lib/src/events/event.dart                Event (конверт журнала)
    lib/src/events/payloads.dart             спецификации payload по типам
    lib/src/events/catalog.dart              eventCatalog, validatePayload, exportPayloadSchemas
    lib/src/formats/param_error.dart         ParamError, ParamsResult, checkArrowValues
    lib/src/formats/shootoff.dart            ShootoffPhase, parseShootoff
    lib/src/formats/protest_window.dart      ProtestWindow
    lib/src/formats/qualification_params.dart
    lib/src/formats/match_params.dart
    lib/src/formats/bracket_params.dart
    lib/src/formats/team_params.dart
    lib/src/formats/discipline_params.dart   конвейер этапов
    lib/src/formats/registry.dart            FormatRegistry, ParamError, ParamsResult
    lib/src/presets/altyn_orda.dart          черновики пресетов @1 (frozen: false)
    lib/src/scoring/event_order.dart         orderEvents
    lib/src/scoring/score_value.dart         ScoreValue, parseValue, validateValue
    lib/src/scoring/subject.dart             SubjectKey
    lib/src/scoring/ledger.dart              SubjectLedger (кандидаты, конфликт, submit)
    lib/src/stage/flags.dart                 StageFlag, коды флагов
    lib/src/stage/entry_status.dart          EntryStatus
    lib/src/stage/qualification.dart         QualificationSnapshot, foldQualification, QualificationState
    lib/src/bracket/seeding.dart             seedPairs
    lib/src/bracket/structure.dart           BracketStructure, MatchSlot
    lib/src/stage/match_state.dart           MatchState, decideMatch
    lib/src/stage/elimination.dart           EliminationSnapshot, foldElimination, EliminationState
    lib/src/ranking/final_ranking.dart       finalRanking
    lib/src/ranking/team_standing.dart       teamStanding
    lib/src/validate_event.dart              validateEvent, legacyImportTypes
    tool/export_schemas.dart                 выгрузка JSON Schema для миграций
    tool/gen_golden_digests.dart             golden-дайджесты сценариев (VM)
    test/support/event_builder.dart          построитель событий со счётчиками триггера
    test/support/scenarios.dart              сценарии, симулятор сетки
    test/golden/                             снимки схем, digests.g.dart
    test/...                                 по одному файлу на модуль
```

Границы: `scoring/` ничего не знает об этапах; `stage/` знает о `scoring/` и `formats/`; `ranking/` читает только выходные типы `stage/`. Файлы держатся маленькими — один модуль, одна ответственность.

---

### Task 1: Каркас monorepo и пакета, утилиты детерминизма

**Files:**
- Create: `.gitignore`, `README.md`
- Create: `packages/core/pubspec.yaml`, `packages/core/analysis_options.yaml`, `packages/core/dart_test.yaml`
- Create: `packages/core/lib/nysana_core.dart`
- Create: `packages/core/lib/src/util/stable_sort.dart`, `packages/core/lib/src/util/safe_int.dart`
- Test: `packages/core/test/util/stable_sort_test.dart`, `packages/core/test/util/safe_int_test.dart`

**Interfaces:**
- Produces: `List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare)`; `int compareIntLists(List<int> a, List<int> b)` (лексикографически, по возрастанию); `const int maxSafeInt`; `int checkedInt(int v)`.

- [ ] **Step 1: Создать каркас**

`.gitignore`:
```
.dart_tool/
build/
pubspec.lock
*.iml
.idea/
```
(`pubspec.lock` не коммитим для пакета-библиотеки.)

`README.md`:
```markdown
# nysana

Monorepo платформы NysanaLive. Спецификация: `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`.

- `packages/core` — `nysana_core`: правила и подсчёт (чистый Dart).
```

`packages/core/pubspec.yaml`:
```yaml
name: nysana_core
description: NysanaLive rules and scoring core. Pure Dart, no I/O.
publish_to: none
version: 0.1.0

environment:
  sdk: ^3.10.0

dependencies:
  crypto: ^3.0.5

dev_dependencies:
  lints: ^5.0.0
  test: ^1.25.0
```

`packages/core/analysis_options.yaml`:
```yaml
include: package:lints/recommended.yaml

analyzer:
  language:
    strict-casts: true
    strict-inference: true
    strict-raw-types: true

linter:
  rules:
    - avoid_dynamic_calls
    - prefer_final_locals
```

`packages/core/dart_test.yaml`:
```yaml
platforms: [vm, chrome]
```

`packages/core/lib/nysana_core.dart`:
```dart
/// NysanaLive rules and scoring core.
library;

export 'src/util/stable_sort.dart';
export 'src/util/safe_int.dart';
```

- [ ] **Step 2: Написать падающие тесты**

`packages/core/test/util/stable_sort_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('stableSorted keeps input order of equal elements', () {
    final items = [
      (k: 2, id: 'a'), (k: 1, id: 'b'), (k: 2, id: 'c'),
      (k: 1, id: 'd'), (k: 2, id: 'e'), (k: 1, id: 'f'),
    ];
    final sorted = stableSorted(items, (x, y) => x.k.compareTo(y.k));
    expect(sorted.map((e) => e.id).join(), 'bdface');
  });

  test('stableSorted does not mutate input and handles short lists', () {
    final input = [3, 1, 2];
    expect(stableSorted(input, (a, b) => a.compareTo(b)), [1, 2, 3]);
    expect(input, [3, 1, 2]);
    expect(stableSorted(<int>[], (a, b) => a.compareTo(b)), isEmpty);
    expect(stableSorted([7], (a, b) => a.compareTo(b)), [7]);
  });

  test('stableSorted is stable on a large list with many ties', () {
    final items = List.generate(1000, (i) => (k: i % 7, i: i));
    final sorted = stableSorted(items, (x, y) => x.k.compareTo(y.k));
    for (var n = 1; n < sorted.length; n++) {
      final p = sorted[n - 1], c = sorted[n];
      expect(p.k < c.k || (p.k == c.k && p.i < c.i), isTrue);
    }
  });

  test('compareIntLists is lexicographic', () {
    expect(compareIntLists([1, 2], [1, 3]), lessThan(0));
    expect(compareIntLists([2], [1, 9]), greaterThan(0));
    expect(compareIntLists([1, 2], [1, 2]), 0);
    expect(compareIntLists([1], [1, 0]), lessThan(0));
  });
}
```

`packages/core/test/util/safe_int_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('checkedInt passes values within 2^53', () {
    expect(checkedInt(maxSafeInt), maxSafeInt);
    expect(checkedInt(-maxSafeInt), -maxSafeInt);
  });
}
```

- [ ] **Step 3: Запустить — убедиться, что падают**

Run (в `packages/core`): `dart pub get; dart test -p vm`
Expected: FAIL — `stableSorted` / `checkedInt` не определены.

- [ ] **Step 4: Реализовать**

`packages/core/lib/src/util/stable_sort.dart`:
```dart
/// Устойчивая сортировка слиянием. `List.sort` в Dart не гарантирует
/// устойчивость, и порядок равных элементов на VM и JS может различаться
/// (спецификация §4.5). Возвращает новый список, вход не меняет.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final list = List<T>.of(items);
  if (list.length < 2) return list;
  final buffer = List<T>.of(list);
  _mergeSort(list, buffer, 0, list.length, compare);
  return list;
}

void _mergeSort<T>(
  List<T> a,
  List<T> buf,
  int lo,
  int hi,
  int Function(T, T) cmp,
) {
  if (hi - lo < 2) return;
  final mid = (lo + hi) >> 1;
  _mergeSort(a, buf, lo, mid, cmp);
  _mergeSort(a, buf, mid, hi, cmp);
  var i = lo, j = mid, k = lo;
  while (i < mid && j < hi) {
    // Строго "<": при равенстве берём из левой половины — это и есть устойчивость.
    if (cmp(a[j], a[i]) < 0) {
      buf[k++] = a[j++];
    } else {
      buf[k++] = a[i++];
    }
  }
  while (i < mid) {
    buf[k++] = a[i++];
  }
  while (j < hi) {
    buf[k++] = a[j++];
  }
  for (var x = lo; x < hi; x++) {
    a[x] = buf[x];
  }
}

/// Лексикографическое сравнение списков целых по возрастанию.
int compareIntLists(List<int> a, List<int> b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return a.length.compareTo(b.length);
}
```

`packages/core/lib/src/util/safe_int.dart`:
```dart
/// Наибольшее целое, точно представимое и на VM, и в JS (2^53 - 1).
const int maxSafeInt = 9007199254740991;

/// Возвращает [v]; в отладке падает, если значение вышло за 2^53 (§4.5).
int checkedInt(int v) {
  assert(v <= maxSafeInt && v >= -maxSafeInt, 'integer $v exceeds 2^53');
  return v;
}
```

- [ ] **Step 5: Запустить на обеих платформах**

Run: `dart test -p vm,chrome`
Expected: PASS (все тесты на vm и chrome).

- [ ] **Step 6: Commit**

```bash
git add .gitignore README.md packages/core
git commit -m "feat(core): scaffold nysana_core with stable sort and safe int"
```

---

### Task 2: Канонический JSON и дайджест

**Files:**
- Create: `packages/core/lib/src/util/canonical_json.dart`
- Modify: `packages/core/lib/nysana_core.dart` (добавить экспорт)
- Test: `packages/core/test/util/canonical_json_test.dart`

**Interfaces:**
- Produces: `String canonicalJson(Object? value)` — ключи map отсортированы по кодовым единицам, без пробелов; допустимы `null`, `bool`, `int`, `String`, `List`, `Map<String, Object?>`; `double` и прочее → `ArgumentError`. `String digestOf(Object? value)` — hex SHA-256 от UTF-8 канонического JSON.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/util/canonical_json_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('sorts keys recursively and has no whitespace', () {
    final v = {
      'b': 1,
      'a': [
        {'z': true, 'y': null},
        'x',
      ],
    };
    expect(canonicalJson(v), '{"a":[{"y":null,"z":true},"x"],"b":1}');
  });

  test('key order of input does not change output', () {
    expect(canonicalJson({'a': 1, 'b': 2}), canonicalJson({'b': 2, 'a': 1}));
  });

  test('escapes strings like JSON', () {
    expect(canonicalJson('a"b\\c\nд'), '"a\\"b\\\\c\\nд"');
  });

  test('rejects non-integral numbers and unsupported types', () {
    expect(() => canonicalJson(1.5), throwsArgumentError);
    expect(() => canonicalJson(Object()), throwsArgumentError);
  });

  test('digestOf is stable hex sha256', () {
    expect(
      digestOf({'a': 1}),
      '015abd7f5cc57a2dd94b7590f04ad8084273905ee33ec5cebeae62276a97f862',
    );
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/util/canonical_json_test.dart`
Expected: FAIL — `canonicalJson` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/util/canonical_json.dart`:
```dart
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'stable_sort.dart';

/// Канонический JSON: ключи отсортированы по кодовым единицам UTF-16,
/// без пробелов. Одинаков на VM и JS — на нём строятся дайджесты
/// детерминизма (§4.5, §8.1).
String canonicalJson(Object? value) {
  final out = StringBuffer();
  _write(value, out);
  return out.toString();
}

/// hex SHA-256 от UTF-8 канонического JSON.
String digestOf(Object? value) =>
    sha256.convert(utf8.encode(canonicalJson(value))).toString();

void _write(Object? v, StringBuffer out) {
  switch (v) {
    case null:
      out.write('null');
    case bool b:
      out.write(b ? 'true' : 'false');
    case int i:
      out.write(i.toString());
    case String s:
      out.write(jsonEncode(s));
    case List<Object?> l:
      out.write('[');
      for (var i = 0; i < l.length; i++) {
        if (i > 0) out.write(',');
        _write(l[i], out);
      }
      out.write(']');
    case Map<String, Object?> m:
      final keys = stableSorted(m.keys, (a, b) => a.compareTo(b));
      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        out.write(jsonEncode(keys[i]));
        out.write(':');
        _write(m[keys[i]], out);
      }
      out.write('}');
    default:
      throw ArgumentError.value(v, 'value', 'not canonical-JSON compatible');
  }
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/util/canonical_json.dart';
```

- [ ] **Step 4: Прогнать тесты**

Эталонный hex в тесте проверен независимо (SHA-256 строки `{"a":1}`).
Run: `dart test -p vm,chrome test/util/canonical_json_test.dart`
Expected: PASS на обеих платформах.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): canonical JSON and sha256 digest"
```

---

### Task 3: DSL полей — проверка JSON и генерация JSON Schema

**Files:**
- Create: `packages/core/lib/src/schema/field_spec.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/schema/field_spec_test.dart`

**Interfaces:**
- Produces (все классы — `final class`, наследники `sealed class FieldSpec`):
  - `List<String> FieldSpec.validate(Object? value)` — пустой список = корректно; ошибки вида `'$.path: message'`.
  - `Map<String, Object?> FieldSpec.toJsonSchema()`.
  - `IntSpec({int min, int max})`, `StringSpec({int minLength = 1, int maxLength = 200, String? pattern})`, `uuidSpec` (константа `StringSpec` с шаблоном uuid), `reasonCodeSpec` (шаблон `^[a-z0-9_]{1,64}$`), `BoolSpec()`, `EnumSpec(List<String> values)`, `ListSpec(FieldSpec item, {int minItems = 0, int maxItems = 1000})`, `NullableSpec(FieldSpec inner)`, `ObjectSpec({Map<String, FieldSpec> required = const {}, Map<String, FieldSpec> optional = const {}})`, `UnionSpec(String discriminator, Map<String, ObjectSpec> variants)`.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/schema/field_spec_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final spec = ObjectSpec(
    required: {
      'n': IntSpec(min: 0, max: 9),
      'kind': EnumSpec(['a', 'b']),
      'items': ListSpec(NullableSpec(IntSpec(min: 0, max: 1)), maxItems: 3),
    },
    optional: {'id': uuidSpec},
  );

  test('accepts a valid object', () {
    expect(spec.validate({'n': 3, 'kind': 'a', 'items': [0, null, 1]}), isEmpty);
  });

  test('rejects extra fields, missing fields and wrong types', () {
    expect(spec.validate({'n': 3, 'kind': 'a', 'items': [], 'x': 1}),
        contains('\$.x: unexpected field'));
    expect(spec.validate({'kind': 'a', 'items': []}),
        contains('\$.n: required'));
    expect(spec.validate({'n': 10, 'kind': 'c', 'items': [2, 0, 0, 0]}), [
      '\$.n: must be <= 9',
      '\$.kind: must be one of [a, b]',
      '\$.items: at most 3 items',
      '\$.items[0]: must be <= 1',
    ]);
    expect(spec.validate({'n': 'x', 'kind': 'a', 'items': []}),
        contains('\$.n: must be an integer'));
    expect(spec.validate({'n': 1, 'kind': 'a', 'items': [], 'id': 'nope'}),
        contains('\$.id: does not match pattern'));
  });

  test('rejects non-integral numbers as integers', () {
    expect(IntSpec(min: 0, max: 9).validate(1.5), ['\$: must be an integer']);
  });

  test('union dispatches on discriminator', () {
    final u = UnionSpec('subject', {
      'end': ObjectSpec(required: {'end': IntSpec(min: 1, max: 50)}),
      'round': ObjectSpec(required: {'round': IntSpec(min: 1, max: 20)}),
    });
    expect(u.validate({'subject': 'end', 'end': 2}), isEmpty);
    expect(u.validate({'subject': 'round', 'end': 2}),
        containsAll(['\$.round: required', '\$.end: unexpected field']));
    expect(u.validate({'subject': 'zzz'}),
        ['\$.subject: must be one of [end, round]']);
  });

  test('generates JSON Schema with additionalProperties false', () {
    final schema = spec.toJsonSchema();
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], false);
    expect(schema['required'], ['items', 'kind', 'n']);
    expect((schema['properties'] as Map)['n'],
        {'type': 'integer', 'minimum': 0, 'maximum': 9});
    final u = UnionSpec('subject', {
      'end': ObjectSpec(required: {'end': IntSpec(min: 1, max: 50)}),
    }).toJsonSchema();
    final variant = (u['oneOf'] as List).single as Map;
    expect((variant['properties'] as Map)['subject'], {'const': 'end'});
    expect(variant['required'], ['end', 'subject']);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/schema/field_spec_test.dart`
Expected: FAIL — `ObjectSpec` не определён.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/schema/field_spec.dart`:
```dart
import '../util/stable_sort.dart';

/// Описание поля JSON. Одно описание даёт и проверку в Dart (основная,
/// §4.4), и JSON Schema для страховки в Postgres через pg_jsonschema.
sealed class FieldSpec {
  const FieldSpec();

  List<String> validate(Object? value) {
    final errors = <String>[];
    check(value, r'$', errors);
    return errors;
  }

  void check(Object? value, String path, List<String> errors);

  Map<String, Object?> toJsonSchema();
}

final class IntSpec extends FieldSpec {
  final int min;
  final int max;
  const IntSpec({required this.min, required this.max});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! int) {
      errors.add('$path: must be an integer');
      return;
    }
    if (value < min) errors.add('$path: must be >= $min');
    if (value > max) errors.add('$path: must be <= $max');
  }

  @override
  Map<String, Object?> toJsonSchema() =>
      {'type': 'integer', 'minimum': min, 'maximum': max};
}

final class StringSpec extends FieldSpec {
  final int minLength;
  final int maxLength;
  final String? pattern;
  const StringSpec({this.minLength = 1, this.maxLength = 200, this.pattern});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! String) {
      errors.add('$path: must be a string');
      return;
    }
    if (value.length < minLength) errors.add('$path: too short');
    if (value.length > maxLength) errors.add('$path: too long');
    final p = pattern;
    if (p != null && !RegExp(p).hasMatch(value)) {
      errors.add('$path: does not match pattern');
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => {
        'type': 'string',
        'minLength': minLength,
        'maxLength': maxLength,
        if (pattern != null) 'pattern': pattern,
      };
}

const StringSpec uuidSpec = StringSpec(
  minLength: 36,
  maxLength: 36,
  pattern:
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

const StringSpec reasonCodeSpec =
    StringSpec(maxLength: 64, pattern: r'^[a-z0-9_]{1,64}$');

final class BoolSpec extends FieldSpec {
  const BoolSpec();

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! bool) errors.add('$path: must be a boolean');
  }

  @override
  Map<String, Object?> toJsonSchema() => {'type': 'boolean'};
}

final class EnumSpec extends FieldSpec {
  final List<String> values;
  const EnumSpec(this.values);

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! String || !values.contains(value)) {
      errors.add('$path: must be one of [${values.join(', ')}]');
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => {'type': 'string', 'enum': values};
}

final class ListSpec extends FieldSpec {
  final FieldSpec item;
  final int minItems;
  final int maxItems;
  const ListSpec(this.item, {this.minItems = 0, this.maxItems = 1000});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! List<Object?>) {
      errors.add('$path: must be a list');
      return;
    }
    if (value.length < minItems) errors.add('$path: at least $minItems items');
    if (value.length > maxItems) errors.add('$path: at most $maxItems items');
    for (var i = 0; i < value.length; i++) {
      item.check(value[i], '$path[$i]', errors);
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => {
        'type': 'array',
        'items': item.toJsonSchema(),
        'minItems': minItems,
        'maxItems': maxItems,
      };
}

final class NullableSpec extends FieldSpec {
  final FieldSpec inner;
  const NullableSpec(this.inner);

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value == null) return;
    inner.check(value, path, errors);
  }

  @override
  Map<String, Object?> toJsonSchema() => {
        'oneOf': [
          {'type': 'null'},
          inner.toJsonSchema(),
        ],
      };
}

final class ObjectSpec extends FieldSpec {
  final Map<String, FieldSpec> required;
  final Map<String, FieldSpec> optional;
  const ObjectSpec({this.required = const {}, this.optional = const {}});

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! Map<String, Object?>) {
      errors.add('$path: must be an object');
      return;
    }
    for (final key in required.keys) {
      if (!value.containsKey(key)) {
        errors.add('$path.$key: required');
      } else {
        required[key]!.check(value[key], '$path.$key', errors);
      }
    }
    for (final key in optional.keys) {
      if (value.containsKey(key)) {
        optional[key]!.check(value[key], '$path.$key', errors);
      }
    }
    for (final key in value.keys) {
      if (!required.containsKey(key) && !optional.containsKey(key)) {
        errors.add('$path.$key: unexpected field');
      }
    }
  }

  @override
  Map<String, Object?> toJsonSchema() => _objectSchema(required, optional);
}

Map<String, Object?> _objectSchema(
  Map<String, FieldSpec> required,
  Map<String, FieldSpec> optional, {
  Map<String, Object?> extraProperties = const {},
  List<String> extraRequired = const [],
}) {
  final properties = <String, Object?>{
    for (final e in required.entries) e.key: e.value.toJsonSchema(),
    for (final e in optional.entries) e.key: e.value.toJsonSchema(),
    ...extraProperties,
  };
  return {
    'type': 'object',
    'additionalProperties': false,
    'properties': properties,
    'required': stableSorted(
      [...required.keys, ...extraRequired],
      (a, b) => a.compareTo(b),
    ),
  };
}

/// Объект с полем-дискриминатором: вариант выбирается по значению
/// [discriminator], остальные поля проверяются по [variants].
final class UnionSpec extends FieldSpec {
  final String discriminator;
  final Map<String, ObjectSpec> variants;
  const UnionSpec(this.discriminator, this.variants);

  @override
  void check(Object? value, String path, List<String> errors) {
    if (value is! Map<String, Object?>) {
      errors.add('$path: must be an object');
      return;
    }
    final tag = value[discriminator];
    final variant = tag is String ? variants[tag] : null;
    if (variant == null) {
      errors.add(
        '$path.$discriminator: must be one of [${variants.keys.join(', ')}]',
      );
      return;
    }
    final rest = Map<String, Object?>.of(value)..remove(discriminator);
    variant.check(rest, path, errors);
  }

  @override
  Map<String, Object?> toJsonSchema() => {
        'oneOf': [
          for (final e in variants.entries)
            _objectSchema(
              e.value.required,
              e.value.optional,
              extraProperties: {
                discriminator: {'const': e.key},
              },
              extraRequired: [discriminator],
            ),
        ],
      };
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/schema/field_spec.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/schema/field_spec_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): field spec DSL with validation and JSON Schema export"
```

---

### Task 4: Конверт события, схемы payload и каталог событий

**Files:**
- Create: `packages/core/lib/src/events/event.dart`, `packages/core/lib/src/events/payloads.dart`, `packages/core/lib/src/events/catalog.dart`
- Create: `packages/core/tool/export_schemas.dart`
- Create: `packages/core/test/golden/event_payload_schemas.json` (генерируется)
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/events/event_test.dart`, `packages/core/test/events/catalog_test.dart`, `packages/core/test/events/schema_snapshot_test.dart`

**Interfaces:**
- Consumes: `FieldSpec` и наследники (Task 3), `canonicalJson` (Task 2).
- Produces:
  - `final class Event` с полями `eventId, type, stageId, unitId?, authorPersonId, onBehalfOfPersonId?, source, supersedesEventId?, authorityRef?, unitEventNo?, stageEventNo?, stageEventNoSeen?, effectiveAtMs, payload`; геттеры `effectiveAuthor`, `isStageEvent`; `Event.fromJson(Map<String, Object?>)`, `toJson()`. JSON-ключи: `event_id, type, stage_id, unit_id, author_person_id, on_behalf_of_person_id, source, supersedes_event_id, authority_ref, unit_event_no, stage_event_no, stage_event_no_seen, effective_at_ms, payload`.
  - `subjectSpec` (дискриминатор `subject`: `end{entry_id,end}`, `round{match_id,round,side,entry_id}`, `shootoff{match_id,side,entry_id,phase}`), `valueSpec` (дискриминатор `kind`: `arrows{arrows: [int|null]}`, `total{total}`).
  - `final class EventTypeSpec {String type; int version; ObjectSpec payload; bool enabledInV1; bool legacyOnly}`.
  - `Map<String, EventTypeSpec> eventCatalog`; `List<String> validatePayload(String type, Object? payload)`; `Map<String, Object?> exportPayloadSchemas()`.

- [ ] **Step 1: Написать падающие тесты конверта и каталога**

`packages/core/test/events/event_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('Event round-trips through JSON with snake_case keys', () {
    final json = <String, Object?>{
      'event_id': '00000000-0000-7000-8000-000000000001',
      'type': 'score.entered',
      'stage_id': '00000000-0000-7000-8000-0000000000aa',
      'unit_id': '00000000-0000-7000-8000-0000000000bb',
      'author_person_id': '00000000-0000-7000-8000-0000000000cc',
      'on_behalf_of_person_id': null,
      'source': 'device',
      'supersedes_event_id': null,
      'authority_ref': null,
      'unit_event_no': 1,
      'stage_event_no': null,
      'stage_event_no_seen': 0,
      'effective_at_ms': 1757570400000,
      'payload': {'x': 1},
    };
    final e = Event.fromJson(json);
    expect(e.isStageEvent, isFalse);
    expect(e.effectiveAuthor, '00000000-0000-7000-8000-0000000000cc');
    expect(e.toJson(), json);
  });

  test('effectiveAuthor is the on-behalf-of person when present', () {
    final e = Event(
      eventId: 'e', type: 'score.entered', stageId: 's',
      authorPersonId: 'head', onBehalfOfPersonId: 'judge',
      source: 'paper', effectiveAtMs: 0, payload: const {},
    );
    expect(e.effectiveAuthor, 'judge');
  });
}
```

`packages/core/test/events/catalog_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const u1 = '00000000-0000-7000-8000-000000000001';
const u2 = '00000000-0000-7000-8000-000000000002';

/// Корректный пример payload для КАЖДОГО типа каталога.
final examples = <String, Map<String, Object?>>{
  'score.entered': {
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 1},
    'value': {'kind': 'arrows', 'arrows': [1, 0, null]},
  },
  'score.submitted': {
    'subject': {'subject': 'round', 'match_id': u1, 'round': 1, 'side': 1, 'entry_id': u2},
  },
  'score.corrected': {
    'value': {'kind': 'total', 'total': 7},
    'reason_code': 'protest_upheld',
  },
  'score.voided': {'reason_code': 'entered_by_mistake'},
  'match.completed': {'match_id': u1},
  'shootoff.measured': {'match_id': u1, 'side': 2, 'entry_id': u2, 'distance_mm': 41},
  'shootoff.judged': {'match_id': u1, 'winner_side': 1, 'reason_code': 'closest_to_center'},
  'confirmation.recorded': {
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 3},
    'outcome': 'accepted',
  },
  'protest.filed': {
    'protest_id': u2,
    'subject': {'subject': 'end', 'entry_id': u1, 'end': 3},
  },
  'protest.decision_signed': {'protest_id': u2, 'outcome': 'rejected'},
  'appeal.filed': {'appeal_id': u1, 'protest_id': u2},
  'appeal.decided': {'appeal_id': u1, 'outcome': 'upheld'},
  'tie.resolved': {
    'groups': [
      {
        'group_key': 'tb:45',
        'members': [u1, u2],
        'order': [u2, u1],
        'method': 'draw',
        'reason_code': 'draw_lots',
        'draw_entropy': '9f3a',
      },
      {
        'group_key': 'tb:40',
        'members': [u1, u2],
        'order': [u1, u2],
        'method': 'shootoff',
        'reason_code': 'repeated_shooting',
        'shootoff_scores': [
          {'entry_id': u1, 'total': 7, 'arrows': [1, 1, 1, 1, 1, 1, 1, 0, 0]},
          {'entry_id': u2, 'total': 5},
        ],
      },
    ],
  },
  'entry.status_changed': {'entry_id': u1, 'status': 'dns', 'reason_code': 'did_not_start'},
  'target.reassigned': {'entry_id': u1, 'target_no': 12, 'position': 'A'},
  'seed.swapped': {'seed_a': 3, 'seed_b': 4, 'reason_code': 'jury_decision'},
  'bracket.override': {'match_id': u1, 'side': 1, 'entry_id': null, 'reason_code': 'jury_decision'},
  'stage.started': {
    'entries': [
      {'entry_id': u1, 'target_no': 12, 'position': 'A'},
    ],
    'seeds': [u1, null],
    'matches': [
      {'match_id': u2, 'kind': 'main', 'round': 1, 'position': 1},
    ],
  },
  'stage.scoring_closed': {},
  'stage.validated': {},
  'stage.certified': {},
  'stage.published': {},
  'certification.revoked': {'reason_code': 'protest_upheld'},
  'stage.protest_window_changed': {'duration_s': 600, 'anchor': 'match_completed'},
  'rules.approve': {
    'tournament_discipline_id': u1,
    'rules_hash': '015abd7f5cc57a2dd94b7590f04ad8084273905ee33ec5cebeae62276a97f862',
  },
  'rules.reapproval_signed': {
    'tournament_discipline_id': u1,
    'from_version': 1,
    'to_version': 2,
    'reason_code': 'core_bug',
  },
  'quarantine.resolved': {
    'outcome': 'accept',
    'filter': {'device_id': u1, 'client_seq_from': 10, 'client_seq_to': 40},
  },
  'timer.started': {'phase': 'end', 'duration_s': 180},
  'timer.paused': {'remaining_ms': 42000},
  'timer.stopped': {},
  'stage.legacy_certified': {},
  'match.legacy_result': {'match_id': u1, 'winner_entry_id': u2},
  'protest.legacy_decided': {'protest_id': u2, 'outcome': 'rejected'},
};

void main() {
  test('every catalog type has a valid example and vice versa', () {
    expect(examples.keys.toSet(), eventCatalog.keys.toSet());
    for (final e in examples.entries) {
      expect(validatePayload(e.key, e.value), isEmpty, reason: e.key);
    }
  });

  test('unknown type is rejected', () {
    expect(validatePayload('score.guessed', {}), ['\$: unknown event type score.guessed']);
  });

  test('extra field, non-integer arrow and wrong subject are rejected', () {
    final withExtra = {...examples['score.voided']!, 'athlete_name': 'x'};
    expect(validatePayload('score.voided', withExtra), ['\$.athlete_name: unexpected field']);
    expect(
      validatePayload('score.entered', {
        'subject': {'subject': 'end', 'entry_id': u1, 'end': 1},
        'value': {'kind': 'arrows', 'arrows': [1.5]},
      }),
      ['\$.value.arrows[0]: must be an integer'],
    );
    expect(
      validatePayload('score.submitted', {
        'subject': {'subject': 'lap', 'entry_id': u1},
      }),
      ['\$.subject.subject: must be one of [end, round, shootoff]'],
    );
  });

  test('deferred features are marked not enabled in v1', () {
    expect(eventCatalog['appeal.filed']!.enabledInV1, isFalse);
    expect(eventCatalog['appeal.decided']!.enabledInV1, isFalse);
    expect(eventCatalog['score.entered']!.enabledInV1, isTrue);
  });

  test('legacy-only types are marked', () {
    expect(
      eventCatalog.values.where((s) => s.legacyOnly).map((s) => s.type).toSet(),
      {'stage.legacy_certified', 'match.legacy_result', 'protest.legacy_decided'},
    );
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падают**

Run: `dart test -p vm test/events`
Expected: FAIL — `Event`, `eventCatalog` не определены.

- [ ] **Step 3: Реализовать конверт**

`packages/core/lib/src/events/event.dart`:
```dart
/// Событие журнала, как его видит ядро. Поля — подмножество колонок
/// `event_log` (§3.6), ключи JSON совпадают с именами колонок.
final class Event {
  final String eventId;
  final String type;
  final String stageId;
  final String? unitId;
  final String authorPersonId;
  final String? onBehalfOfPersonId;

  /// device | paper | manual_import | legacy_import
  final String source;
  final String? supersedesEventId;
  final String? authorityRef;
  final int? unitEventNo;
  final int? stageEventNo;
  final int? stageEventNoSeen;

  /// Эффективное время (§2.8), миллисекунды UTC. Единственное время в ядре.
  final int effectiveAtMs;
  final Map<String, Object?> payload;

  const Event({
    required this.eventId,
    required this.type,
    required this.stageId,
    this.unitId,
    required this.authorPersonId,
    this.onBehalfOfPersonId,
    required this.source,
    this.supersedesEventId,
    this.authorityRef,
    this.unitEventNo,
    this.stageEventNo,
    this.stageEventNoSeen,
    required this.effectiveAtMs,
    required this.payload,
  });

  /// Чей это ввод по смыслу: при вводе с бумажной карточки — названный
  /// судья, а не главный судья, набравший значения (§2.7).
  String get effectiveAuthor => onBehalfOfPersonId ?? authorPersonId;

  /// Событие уровня этапа (lifecycle), упорядочивается по stage_event_no.
  bool get isStageEvent => stageEventNo != null;

  factory Event.fromJson(Map<String, Object?> j) => Event(
        eventId: j['event_id'] as String,
        type: j['type'] as String,
        stageId: j['stage_id'] as String,
        unitId: j['unit_id'] as String?,
        authorPersonId: j['author_person_id'] as String,
        onBehalfOfPersonId: j['on_behalf_of_person_id'] as String?,
        source: j['source'] as String,
        supersedesEventId: j['supersedes_event_id'] as String?,
        authorityRef: j['authority_ref'] as String?,
        unitEventNo: j['unit_event_no'] as int?,
        stageEventNo: j['stage_event_no'] as int?,
        stageEventNoSeen: j['stage_event_no_seen'] as int?,
        effectiveAtMs: j['effective_at_ms'] as int,
        payload: Map<String, Object?>.from(j['payload'] as Map),
      );

  Map<String, Object?> toJson() => {
        'event_id': eventId,
        'type': type,
        'stage_id': stageId,
        'unit_id': unitId,
        'author_person_id': authorPersonId,
        'on_behalf_of_person_id': onBehalfOfPersonId,
        'source': source,
        'supersedes_event_id': supersedesEventId,
        'authority_ref': authorityRef,
        'unit_event_no': unitEventNo,
        'stage_event_no': stageEventNo,
        'stage_event_no_seen': stageEventNoSeen,
        'effective_at_ms': effectiveAtMs,
        'payload': payload,
      };
}
```

- [ ] **Step 4: Реализовать спецификации payload**

`packages/core/lib/src/events/payloads.dart`:
```dart
import '../schema/field_spec.dart';

/// Разрешённые поля payload по типам событий (§3.9: только id, значения,
/// коды). Свободного текста нет — он живёт в event_note.

const _side = IntSpec(min: 1, max: 2);

const UnionSpec subjectSpec = UnionSpec('subject', {
  'end': ObjectSpec(required: {
    'entry_id': uuidSpec,
    'end': IntSpec(min: 1, max: 50),
  }),
  'round': ObjectSpec(required: {
    'match_id': uuidSpec,
    'round': IntSpec(min: 1, max: 20),
    'side': _side,
    'entry_id': uuidSpec,
  }),
  'shootoff': ObjectSpec(required: {
    'match_id': uuidSpec,
    'side': _side,
    'entry_id': uuidSpec,
    'phase': IntSpec(min: 1, max: 10),
  }),
});

const UnionSpec valueSpec = UnionSpec('kind', {
  'arrows': ObjectSpec(required: {
    'arrows': ListSpec(
      NullableSpec(IntSpec(min: 0, max: 10)),
      minItems: 1,
      maxItems: 20,
    ),
  }),
  'total': ObjectSpec(required: {'total': IntSpec(min: 0, max: 1000)}),
});

const _outcome = EnumSpec(['upheld', 'rejected']);

const Map<String, ObjectSpec> payloadSpecs = {
  'score.entered': ObjectSpec(required: {'subject': subjectSpec, 'value': valueSpec}),
  'score.submitted': ObjectSpec(required: {'subject': subjectSpec}),
  'score.corrected': ObjectSpec(required: {'value': valueSpec, 'reason_code': reasonCodeSpec}),
  'score.voided': ObjectSpec(required: {'reason_code': reasonCodeSpec}),
  'match.completed': ObjectSpec(required: {'match_id': uuidSpec}),
  'shootoff.measured': ObjectSpec(required: {
    'match_id': uuidSpec,
    'side': _side,
    'entry_id': uuidSpec,
    'distance_mm': IntSpec(min: 0, max: 100000),
  }),
  'shootoff.judged': ObjectSpec(required: {
    'match_id': uuidSpec,
    'winner_side': _side,
    'reason_code': reasonCodeSpec,
  }),
  'confirmation.recorded': ObjectSpec(required: {
    'subject': subjectSpec,
    'outcome': EnumSpec(['accepted', 'disputed']),
  }),
  'protest.filed': ObjectSpec(required: {'protest_id': uuidSpec, 'subject': subjectSpec}),
  'protest.decision_signed': ObjectSpec(required: {'protest_id': uuidSpec, 'outcome': _outcome}),
  'appeal.filed': ObjectSpec(required: {'appeal_id': uuidSpec, 'protest_id': uuidSpec}),
  'appeal.decided': ObjectSpec(required: {'appeal_id': uuidSpec, 'outcome': _outcome}),
  'tie.resolved': ObjectSpec(required: {
    'groups': ListSpec(
      ObjectSpec(
        required: {
          'group_key': StringSpec(maxLength: 200),
          'members': ListSpec(uuidSpec, minItems: 2, maxItems: 500),
          'order': ListSpec(uuidSpec, minItems: 2, maxItems: 500),
          'method': EnumSpec(['shootoff', 'draw', 'protocol', 'other']),
          'reason_code': reasonCodeSpec,
        },
        optional: {
          'draw_entropy': StringSpec(maxLength: 512, pattern: r'^[0-9a-f]{2,512}$'),
          // Счёт перестрелки для протокола (колонка Repeated Shooting).
          // Только при method: shootoff; ядро его не пересчитывает, но
          // проверяет, что порядок ему не противоречит (Task 8).
          'shootoff_scores': ListSpec(
            ObjectSpec(
              required: {'entry_id': uuidSpec, 'total': IntSpec(min: 0, max: 1000)},
              optional: {'arrows': ListSpec(IntSpec(min: 0, max: 10), maxItems: 20)},
            ),
            minItems: 2,
            maxItems: 500,
          ),
        },
      ),
      minItems: 1,
      maxItems: 100,
    ),
  }),
  'entry.status_changed': ObjectSpec(required: {
    'entry_id': uuidSpec,
    'status': EnumSpec(['active', 'dns', 'withdrawn', 'dsq']),
    'reason_code': reasonCodeSpec,
  }),
  'target.reassigned': ObjectSpec(required: {
    'entry_id': uuidSpec,
    'target_no': IntSpec(min: 1, max: 500),
    'position': StringSpec(maxLength: 1, pattern: r'^[A-H]$'),
  }),
  'seed.swapped': ObjectSpec(required: {
    'seed_a': IntSpec(min: 1, max: 1024),
    'seed_b': IntSpec(min: 1, max: 1024),
    'reason_code': reasonCodeSpec,
  }),
  'bracket.override': ObjectSpec(required: {
    'match_id': uuidSpec,
    'side': _side,
    'entry_id': NullableSpec(uuidSpec),
    'reason_code': reasonCodeSpec,
  }),
  'stage.started': ObjectSpec(
    required: {
      'entries': ListSpec(
        ObjectSpec(
          required: {'entry_id': uuidSpec},
          optional: {
            'target_no': IntSpec(min: 1, max: 500),
            'position': StringSpec(maxLength: 1, pattern: r'^[A-H]$'),
          },
        ),
        maxItems: 2000,
      ),
    },
    optional: {
      'seeds': ListSpec(NullableSpec(uuidSpec), maxItems: 1024),
      'matches': ListSpec(
        ObjectSpec(required: {
          'match_id': uuidSpec,
          'kind': EnumSpec(['main', 'third']),
          'round': IntSpec(min: 1, max: 20),
          'position': IntSpec(min: 1, max: 512),
        }),
        maxItems: 1024,
      ),
    },
  ),
  'stage.scoring_closed': ObjectSpec(),
  'stage.validated': ObjectSpec(),
  'stage.certified': ObjectSpec(),
  'stage.published': ObjectSpec(),
  'certification.revoked': ObjectSpec(required: {'reason_code': reasonCodeSpec}),
  'stage.protest_window_changed': ObjectSpec(required: {
    'duration_s': IntSpec(min: 0, max: 86400),
    'anchor': EnumSpec(['unit_submitted', 'match_completed', 'stage_completed']),
  }),
  'rules.approve': ObjectSpec(required: {
    'tournament_discipline_id': uuidSpec,
    'rules_hash': StringSpec(minLength: 64, maxLength: 64, pattern: r'^[0-9a-f]{64}$'),
  }),
  'rules.reapproval_signed': ObjectSpec(required: {
    'tournament_discipline_id': uuidSpec,
    'from_version': IntSpec(min: 1, max: 1000),
    'to_version': IntSpec(min: 1, max: 1000),
    'reason_code': reasonCodeSpec,
  }),
  'quarantine.resolved': ObjectSpec(
    required: {'outcome': EnumSpec(['accept', 'reject'])},
    optional: {
      'event_ids': ListSpec(uuidSpec, minItems: 1, maxItems: 10000),
      'filter': ObjectSpec(optional: {
        'device_id': uuidSpec,
        'lease_id': uuidSpec,
        'client_seq_from': IntSpec(min: 0, max: 9007199254740991),
        'client_seq_to': IntSpec(min: 0, max: 9007199254740991),
        'reason': reasonCodeSpec,
      }),
    },
  ),
  'timer.started': ObjectSpec(required: {
    'phase': StringSpec(maxLength: 32, pattern: r'^[a-z0-9_]{1,32}$'),
    'duration_s': IntSpec(min: 1, max: 3600),
  }),
  'timer.paused': ObjectSpec(required: {'remaining_ms': IntSpec(min: 0, max: 3600000)}),
  'timer.stopped': ObjectSpec(),
  'stage.legacy_certified': ObjectSpec(),
  'match.legacy_result': ObjectSpec(required: {
    'match_id': uuidSpec,
    'winner_entry_id': uuidSpec,
  }),
  'protest.legacy_decided': ObjectSpec(required: {'protest_id': uuidSpec, 'outcome': _outcome}),
};
```

- [ ] **Step 5: Реализовать каталог**

`packages/core/lib/src/events/catalog.dart`:
```dart
import '../schema/field_spec.dart';
import 'payloads.dart';

final class EventTypeSpec {
  final String type;

  /// Версия схемы payload. Любое изменение схемы — новая версия (§8.1).
  final int version;
  final ObjectSpec payload;

  /// false — функция «после v1» (§11); триггер отвечает not_enabled_in_v1.
  final bool enabledInV1;

  /// Только для роли nysana_import и source: legacy_import (§2.2).
  final bool legacyOnly;

  const EventTypeSpec({
    required this.type,
    required this.version,
    required this.payload,
    this.enabledInV1 = true,
    this.legacyOnly = false,
  });
}

const _notInV1 = {'appeal.filed', 'appeal.decided'};
const _legacyOnly = {
  'stage.legacy_certified',
  'match.legacy_result',
  'protest.legacy_decided',
};

final Map<String, EventTypeSpec> eventCatalog = {
  for (final e in payloadSpecs.entries)
    e.key: EventTypeSpec(
      type: e.key,
      version: 1,
      payload: e.value,
      enabledInV1: !_notInV1.contains(e.key),
      legacyOnly: _legacyOnly.contains(e.key),
    ),
};

/// Проверка payload по списку разрешённых полей (§3.9). Пустой список —
/// payload корректен.
List<String> validatePayload(String type, Object? payload) {
  final spec = eventCatalog[type];
  if (spec == null) return [r'$: unknown event type ' + type];
  return spec.payload.validate(payload);
}

/// Схемы для миграции `event_payload_schema(type, version, schema)`.
Map<String, Object?> exportPayloadSchemas() => {
      for (final s in eventCatalog.values)
        s.type: {
          'version': s.version,
          'enabled_in_v1': s.enabledInV1,
          'legacy_only': s.legacyOnly,
          'schema': s.payload.toJsonSchema(),
        },
    };
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/events/event.dart';
export 'src/events/payloads.dart';
export 'src/events/catalog.dart';
```

- [ ] **Step 6: Прогнать тесты конверта и каталога**

Run: `dart test -p vm,chrome test/events/event_test.dart test/events/catalog_test.dart`
Expected: PASS.

- [ ] **Step 7: Инструмент выгрузки схем и снимок**

`packages/core/tool/export_schemas.dart`:
```dart
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';

/// Выгружает JSON Schema для миграций (подпроект 2) и golden-снимков.
/// dart run tool/export_schemas.dart [outDir]   (по умолчанию build/schemas)
void main(List<String> args) {
  final outDir = args.isNotEmpty ? args.first : 'build/schemas';
  Directory(outDir).createSync(recursive: true);
  File('$outDir/event_payload_schemas.json')
      .writeAsStringSync(canonicalJson(exportPayloadSchemas()));
  stdout.writeln('schemas written to $outDir');
}
```

Сгенерировать снимок: `dart run tool/export_schemas.dart test/golden`

`packages/core/test/events/schema_snapshot_test.dart`:
```dart
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final golden = jsonDecode(
    File('test/golden/event_payload_schemas.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final current = exportPayloadSchemas();

  test('changed payload schema must bump its type version', () {
    for (final type in current.keys) {
      final g = golden[type] as Map<String, Object?>?;
      if (g == null) continue; // новый тип
      final c = current[type]! as Map<String, Object?>;
      if (canonicalJson(g['schema']) != canonicalJson(c['schema'])) {
        expect(c['version'] as int, greaterThan(g['version'] as int),
            reason: '$type schema changed without a version bump');
      }
    }
  });

  test('golden snapshot is up to date (regenerate with tool/export_schemas.dart test/golden)', () {
    expect(canonicalJson(current), canonicalJson(golden));
  });
}
```

Run: `dart test -p vm test/events/schema_snapshot_test.dart`
Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add packages/core
git commit -m "feat(core): event envelope, payload allowlist schemas and catalog"
```

---

### Task 5: Параметры форматов, конвейер дисциплины, проверка параметров

**Files:**
- Create: `packages/core/lib/src/formats/param_error.dart`, `shootoff.dart`, `protest_window.dart`, `qualification_params.dart`, `match_params.dart`, `bracket_params.dart`, `team_params.dart`, `discipline_params.dart`, `registry.dart` (все в `packages/core/lib/src/formats/`)
- Modify: `packages/core/lib/nysana_core.dart`, `packages/core/tool/export_schemas.dart`, `packages/core/test/events/schema_snapshot_test.dart`
- Create: `packages/core/test/golden/param_schemas.json` (генерируется)
- Test: `packages/core/test/formats/params_test.dart`

**Interfaces:**
- Consumes: FieldSpec DSL (Task 3), `digestOf`, `canonicalJson` (Task 2).
- Produces:
  - `final class ParamError {String path; String code; String message}`; коды: `schema`, `semantic`, `not_enabled_in_v1`.
  - `sealed class ParamsResult<T>`; `ParamsOk<T>(T value)`; `ParamsInvalid<T>(List<ParamError> errors)`.
  - `sealed class ShootoffPhase`; `ArrowsPhase {int arrows; List<int> arrowValues; int get maxTotal}`; `ClosestToCenterPhase {String measure}` (`mm` | `judged`).
  - `final class ProtestWindow {int durationS; String anchor}`.
  - `sealed class TiebreakElement`; `TotalTb`, `CountEndValueTb(int value)`, `CountArrowValueTb(int value)`, `MarkerTb(String kind)`.
  - `final class QualificationParams {int ends; int arrowsPerEnd; List<int> arrowValues; String input; String entryMode; List<TiebreakElement> tiebreak; int? endTimeS; List<String>? endSchedule; ProtestWindow? protestWindow; int get maxArrowValue; int get maxEndTotal}`.
  - `final class MatchCumulativeParams {int rounds; int arrowsPerRound; List<int> arrowValues; String input; String entryMode; List<ShootoffPhase> shootoff; int? endTimeS; ProtestWindow? protestWindow; int get maxRoundTotal}`.
  - `sealed class BracketSize {int resolve(int participants)}`; `FixedBracketSize(int size)`; `RuleBracketSize(List<SizeRule> rules)`; `SizeRule {int size; int? lt; int? lte}`.
  - `final class BracketParams {BracketSize size; bool thirdPlace; String dsqEffect; MatchCumulativeParams match; ProtestWindow? protestWindow}`.
  - `final class TeamStandingParams {String groupBy; String mode; List<int>? points; int? bestN}`.
  - `final class DisciplineParams {QualificationParams qualification; BracketParams? bracket}` (если `bracket != null`, квалификация отбирает в сетку).
  - `ParamsResult<DisciplineParams> parseDisciplineParams(Object? json)`; `ParamsResult<TeamStandingParams> parseTeamStandingParams(Object? json)`; `String paramsHash(Object? json)` (= `digestOf`, значение для `params_validated_hash`); `Map<String, Object?> exportParamSchemas()`.

JSON фаз перестрелки несёт дискриминатор `kind` (`{"kind":"arrows","arrows":9,"arrow_values":[0,1]}`, `{"kind":"closest_to_center","measure":"mm"}`) — это уточнение формы примера из §4.2 спецификации, смысл тот же.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/formats/params_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

Map<String, Object?> qual({
  String entryMode = 'single',
  List<Object?>? tiebreak,
  List<Object?>? endSchedule,
}) => {
      'ends': 7,
      'arrows_per_end': 9,
      'arrow_values': [0, 1],
      'input': 'per_arrow',
      'entry_mode': entryMode,
      'tiebreak': tiebreak ?? [{'kind': 'total'}, {'kind': 'shootoff'}],
      'end_time_s': 180,
      if (endSchedule != null) 'end_schedule': endSchedule,
    };

Map<String, Object?> bracket({Map<String, Object?>? size, List<Object?>? shootoff}) => {
      'bracket_size': size ?? {'kind': 'fixed', 'size': 32},
      'third_place': true,
      'byes': 'top_seeds',
      'dsq_effect': 'annul_all',
      'protest_window': {'duration_s': 1800, 'anchor': 'match_completed'},
      'match': {
        'format': 'match.cumulative@1',
        'params': {
          'rounds': 3,
          'arrows_per_round': 9,
          'arrow_values': [0, 1],
          'input': 'per_arrow',
          'entry_mode': 'single',
          'shootoff': shootoff ??
              [
                {'kind': 'arrows', 'arrows': 9, 'arrow_values': [0, 1]},
                {'kind': 'arrows', 'arrows': 1, 'arrow_values': [0, 1]},
                {'kind': 'closest_to_center', 'measure': 'mm'},
              ],
        },
      },
    };

Map<String, Object?> discipline(Map<String, Object?> q, Map<String, Object?>? b) => {
      'stages': [
        {
          'format': 'qualification.ends@1',
          'params': q,
          if (b != null) 'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
        },
        if (b != null) {'format': 'bracket.single_elimination@1', 'params': b},
      ],
    };

List<String> codes(ParamsResult<Object?> r) => switch (r) {
      ParamsOk() => const [],
      ParamsInvalid(:final errors) => [for (final e in errors) '${e.code}@${e.path}'],
    };

void main() {
  test('valid qualification + bracket pipeline parses', () {
    final r = parseDisciplineParams(discipline(qual(), bracket()));
    expect(r, isA<ParamsOk<DisciplineParams>>());
    final p = (r as ParamsOk<DisciplineParams>).value;
    expect(p.qualification.maxEndTotal, 9);
    expect(p.bracket!.match.maxRoundTotal, 9);
    expect(p.bracket!.size.resolve(128), 32);
    expect(p.bracket!.match.shootoff.last, isA<ClosestToCenterPhase>());
  });

  test('schema errors are reported with path', () {
    final bad = discipline(qual(), bracket())..['extra'] = 1;
    expect(codes(parseDisciplineParams(bad)), ['schema@\$.extra']);
  });

  test('double entry is not enabled in v1', () {
    expect(codes(parseDisciplineParams(discipline(qual(entryMode: 'double'), null))),
        ['not_enabled_in_v1@\$.stages[0].params.entry_mode']);
  });

  test('tiebreak must start with total; count_arrow_value must be an allowed value', () {
    expect(
      codes(parseDisciplineParams(discipline(qual(tiebreak: [{'kind': 'tie'}]), null))),
      ['semantic@\$.stages[0].params.tiebreak[0]'],
    );
    expect(
      codes(parseDisciplineParams(discipline(
          qual(tiebreak: [{'kind': 'total'}, {'kind': 'count_arrow_value', 'value': 5}]), null))),
      ['semantic@\$.stages[0].params.tiebreak[1]'],
    );
  });

  test('end_schedule length must equal ends', () {
    expect(codes(parseDisciplineParams(discipline(qual(endSchedule: ['classic']), null))),
        ['semantic@\$.stages[0].params.end_schedule']);
  });

  test('bracket size must be a power of two', () {
    expect(
      codes(parseDisciplineParams(discipline(qual(), bracket(size: {'kind': 'fixed', 'size': 24})))),
      ['semantic@\$.stages[1].params.bracket_size.size'],
    );
  });

  test('size rule resolves by participants and needs a catch-all', () {
    final rule = {
      'kind': 'rule',
      'rule': [
        {'lt': 50, 'size': 8},
        {'lte': 100, 'size': 16},
        {'size': 32},
      ],
    };
    final p = (parseDisciplineParams(discipline(qual(), bracket(size: rule)))
            as ParamsOk<DisciplineParams>)
        .value;
    expect([49, 50, 100, 101].map(p.bracket!.size.resolve), [8, 16, 16, 32]);
    final noCatchAll = {
      'kind': 'rule',
      'rule': [
        {'lt': 50, 'size': 8},
      ],
    };
    expect(codes(parseDisciplineParams(discipline(qual(), bracket(size: noCatchAll)))),
        ['semantic@\$.stages[1].params.bracket_size.rule']);
  });

  test('closest_to_center must be the last shootoff phase; values strictly increasing', () {
    expect(
      codes(parseDisciplineParams(discipline(
          qual(),
          bracket(shootoff: [
            {'kind': 'closest_to_center', 'measure': 'mm'},
            {'kind': 'arrows', 'arrows': 1, 'arrow_values': [1, 0]},
          ])))),
      [
        'semantic@\$.stages[1].params.match.params.shootoff[0]',
        'semantic@\$.stages[1].params.match.params.shootoff[1].arrow_values',
      ],
    );
  });

  test('bracket stage requires advance on qualification', () {
    final d = discipline(qual(), bracket());
    ((d['stages'] as List)[0] as Map).remove('advance');
    expect(codes(parseDisciplineParams(d)), ['semantic@\$.stages[0].advance']);
  });

  test('team standing: points mode needs points; medals mode forbids them', () {
    expect(parseTeamStandingParams({'group_by': 'country', 'mode': 'medals'}),
        isA<ParamsOk<TeamStandingParams>>());
    expect(codes(parseTeamStandingParams({'group_by': 'country', 'mode': 'points_by_place'})),
        ['semantic@\$.points']);
    expect(
        codes(parseTeamStandingParams(
            {'group_by': 'country', 'mode': 'medals', 'points': [3, 2, 1]})),
        ['semantic@\$.points']);
  });

  test('paramsHash is stable under key order', () {
    expect(paramsHash({'a': 1, 'b': [2]}), paramsHash({'b': [2], 'a': 1}));
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/formats/params_test.dart`
Expected: FAIL — `parseDisciplineParams` не определена.

- [ ] **Step 3: Реализовать ошибки, перестрелку и окно протеста**

`packages/core/lib/src/formats/param_error.dart`:
```dart
final class ParamError {
  final String path;

  /// schema | semantic | not_enabled_in_v1
  final String code;
  final String message;
  const ParamError(this.path, this.code, this.message);

  /// Из строки ошибки FieldSpec вида "$.a.b: message".
  factory ParamError.fromSchema(String s) {
    final i = s.indexOf(': ');
    return ParamError(s.substring(0, i), 'schema', s.substring(i + 2));
  }

  @override
  String toString() => '$code@$path: $message';
}

sealed class ParamsResult<T> {
  const ParamsResult();
}

final class ParamsOk<T> extends ParamsResult<T> {
  final T value;
  const ParamsOk(this.value);
}

final class ParamsInvalid<T> extends ParamsResult<T> {
  final List<ParamError> errors;
  const ParamsInvalid(this.errors);
}

/// Значения стрел должны строго возрастать (и тем самым быть уникальны).
void checkArrowValues(List<int> values, String path, List<ParamError> out) {
  for (var i = 1; i < values.length; i++) {
    if (values[i] <= values[i - 1]) {
      out.add(ParamError(path, 'semantic', 'arrow_values must be strictly increasing'));
      return;
    }
  }
}
```

`packages/core/lib/src/formats/shootoff.dart`:
```dart
import '../schema/field_spec.dart';
import 'param_error.dart';

const ListSpec arrowValuesSpec =
    ListSpec(IntSpec(min: 0, max: 10), minItems: 1, maxItems: 11);

const UnionSpec shootoffPhaseSpec = UnionSpec('kind', {
  'arrows': ObjectSpec(required: {
    'arrows': IntSpec(min: 1, max: 20),
    'arrow_values': arrowValuesSpec,
  }),
  'closest_to_center': ObjectSpec(required: {
    'measure': EnumSpec(['mm', 'judged']),
  }),
});

const ListSpec shootoffSpec = ListSpec(shootoffPhaseSpec, maxItems: 10);

/// Фаза перестрелки (§4.2). Фазы идут по порядку, пока равенство
/// не разрешится.
sealed class ShootoffPhase {
  const ShootoffPhase();

  static ShootoffPhase fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'arrows' => ArrowsPhase(
            arrows: j['arrows'] as int,
            arrowValues: (j['arrow_values'] as List).cast<int>(),
          ),
        _ => ClosestToCenterPhase(measure: j['measure'] as String),
      };
}

final class ArrowsPhase extends ShootoffPhase {
  final int arrows;
  final List<int> arrowValues;
  const ArrowsPhase({required this.arrows, required this.arrowValues});
  int get maxTotal => arrows * arrowValues.last;
}

/// Ближе к центру: замер в мм (shootoff.measured) или решение судьи
/// (shootoff.judged).
final class ClosestToCenterPhase extends ShootoffPhase {
  final String measure;
  const ClosestToCenterPhase({required this.measure});
}

List<ShootoffPhase> parseShootoff(
  List<Object?> json,
  String path,
  List<ParamError> out,
) {
  final phases = <ShootoffPhase>[];
  for (var i = 0; i < json.length; i++) {
    final phase = ShootoffPhase.fromJson(json[i] as Map<String, Object?>);
    if (phase is ClosestToCenterPhase && i != json.length - 1) {
      out.add(ParamError('$path[$i]', 'semantic', 'closest_to_center must be the last phase'));
    }
    if (phase is ArrowsPhase) {
      checkArrowValues(phase.arrowValues, '$path[$i].arrow_values', out);
    }
    phases.add(phase);
  }
  return phases;
}
```

`packages/core/lib/src/formats/protest_window.dart`:
```dart
import '../schema/field_spec.dart';

const ObjectSpec protestWindowSpec = ObjectSpec(required: {
  'duration_s': IntSpec(min: 0, max: 86400),
  'anchor': EnumSpec(['unit_submitted', 'match_completed', 'stage_completed']),
});

/// Окно протеста этапа (§2.5): длительность и момент отсчёта.
final class ProtestWindow {
  final int durationS;
  final String anchor;
  const ProtestWindow({required this.durationS, required this.anchor});

  factory ProtestWindow.fromJson(Map<String, Object?> j) => ProtestWindow(
        durationS: j['duration_s'] as int,
        anchor: j['anchor'] as String,
      );
}
```

- [ ] **Step 4: Реализовать параметры квалификации и дуэли**

`packages/core/lib/src/formats/qualification_params.dart`:
```dart
import '../schema/field_spec.dart';
import 'param_error.dart';
import 'protest_window.dart';
import 'shootoff.dart';

const UnionSpec tiebreakElementSpec = UnionSpec('kind', {
  'total': ObjectSpec(),
  'count_end_value': ObjectSpec(required: {'value': IntSpec(min: 0, max: 1000)}),
  'count_arrow_value': ObjectSpec(required: {'value': IntSpec(min: 0, max: 10)}),
  'shootoff': ObjectSpec(),
  'tie': ObjectSpec(),
});

const ObjectSpec qualificationSpec = ObjectSpec(
  required: {
    'ends': IntSpec(min: 1, max: 50),
    'arrows_per_end': IntSpec(min: 1, max: 20),
    'arrow_values': arrowValuesSpec,
    'input': EnumSpec(['per_arrow', 'end_total']),
    'entry_mode': EnumSpec(['single', 'double']),
    'tiebreak': ListSpec(tiebreakElementSpec, minItems: 1, maxItems: 10),
  },
  optional: {
    'end_time_s': IntSpec(min: 1, max: 3600),
    'end_schedule': ListSpec(
      StringSpec(maxLength: 32, pattern: r'^[a-z0-9_]{1,32}$'),
      maxItems: 50,
    ),
    'arrows_per_member': IntSpec(min: 1, max: 20),
    'protest_window': protestWindowSpec,
  },
);

/// Элемент цепочки тай-брейков (§4.3). `shootoff` и `tie` — маркеры:
/// дальше равенство разрешается только событием tie.resolved.
sealed class TiebreakElement {
  const TiebreakElement();

  static TiebreakElement fromJson(Map<String, Object?> j) => switch (j['kind']) {
        'total' => const TotalTb(),
        'count_end_value' => CountEndValueTb(j['value'] as int),
        'count_arrow_value' => CountArrowValueTb(j['value'] as int),
        _ => MarkerTb(j['kind'] as String),
      };
}

final class TotalTb extends TiebreakElement {
  const TotalTb();
}

final class CountEndValueTb extends TiebreakElement {
  final int value;
  const CountEndValueTb(this.value);
}

final class CountArrowValueTb extends TiebreakElement {
  final int value;
  const CountArrowValueTb(this.value);
}

final class MarkerTb extends TiebreakElement {
  final String kind;
  const MarkerTb(this.kind);
}

final class QualificationParams {
  final int ends;
  final int arrowsPerEnd;
  final List<int> arrowValues;

  /// per_arrow | end_total
  final String input;

  /// single (v1) | double (после v1)
  final String entryMode;
  final List<TiebreakElement> tiebreak;
  final int? endTimeS;
  final List<String>? endSchedule;
  final ProtestWindow? protestWindow;

  const QualificationParams({
    required this.ends,
    required this.arrowsPerEnd,
    required this.arrowValues,
    required this.input,
    required this.entryMode,
    required this.tiebreak,
    this.endTimeS,
    this.endSchedule,
    this.protestWindow,
  });

  int get maxArrowValue => arrowValues.last;
  int get maxEndTotal => arrowsPerEnd * maxArrowValue;

  /// Вход уже прошёл qualificationSpec.
  static QualificationParams parse(
    Map<String, Object?> j,
    String path,
    List<ParamError> out,
  ) {
    final arrowValues = (j['arrow_values'] as List).cast<int>();
    checkArrowValues(arrowValues, '$path.arrow_values', out);
    if (j['entry_mode'] == 'double') {
      out.add(ParamError('$path.entry_mode', 'not_enabled_in_v1', 'double entry is after v1'));
    }
    if (j.containsKey('arrows_per_member')) {
      out.add(ParamError('$path.arrows_per_member', 'not_enabled_in_v1', 'team programs are after v1'));
    }
    final tbJson = (j['tiebreak'] as List).cast<Map<String, Object?>>();
    final tiebreak = [for (final t in tbJson) TiebreakElement.fromJson(t)];
    if (tiebreak.first is! TotalTb) {
      out.add(ParamError('$path.tiebreak[0]', 'semantic', 'tiebreak must start with total'));
    }
    for (var i = 0; i < tiebreak.length; i++) {
      final t = tiebreak[i];
      if (t is CountArrowValueTb && !arrowValues.contains(t.value)) {
        out.add(ParamError('$path.tiebreak[$i]', 'semantic', 'value is not an allowed arrow value'));
      }
    }
    final ends = j['ends'] as int;
    final schedule = (j['end_schedule'] as List?)?.cast<String>();
    if (schedule != null && schedule.length != ends) {
      out.add(ParamError('$path.end_schedule', 'semantic', 'end_schedule length must equal ends'));
    }
    final pw = j['protest_window'] as Map<String, Object?>?;
    return QualificationParams(
      ends: ends,
      arrowsPerEnd: j['arrows_per_end'] as int,
      arrowValues: arrowValues,
      input: j['input'] as String,
      entryMode: j['entry_mode'] as String,
      tiebreak: tiebreak,
      endTimeS: j['end_time_s'] as int?,
      endSchedule: schedule,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}
```

`packages/core/lib/src/formats/match_params.dart`:
```dart
import '../schema/field_spec.dart';
import 'param_error.dart';
import 'protest_window.dart';
import 'shootoff.dart';

const ObjectSpec matchCumulativeSpec = ObjectSpec(
  required: {
    'rounds': IntSpec(min: 1, max: 20),
    'arrows_per_round': IntSpec(min: 1, max: 20),
    'arrow_values': arrowValuesSpec,
    'input': EnumSpec(['per_arrow', 'end_total']),
    'entry_mode': EnumSpec(['single', 'double']),
    'shootoff': shootoffSpec,
  },
  optional: {
    'end_time_s': IntSpec(min: 1, max: 3600),
    'protest_window': protestWindowSpec,
  },
);

/// Дуэль по сумме раундов (match.cumulative@1).
final class MatchCumulativeParams {
  final int rounds;
  final int arrowsPerRound;
  final List<int> arrowValues;
  final String input;
  final String entryMode;
  final List<ShootoffPhase> shootoff;
  final int? endTimeS;
  final ProtestWindow? protestWindow;

  const MatchCumulativeParams({
    required this.rounds,
    required this.arrowsPerRound,
    required this.arrowValues,
    required this.input,
    required this.entryMode,
    required this.shootoff,
    this.endTimeS,
    this.protestWindow,
  });

  int get maxRoundTotal => arrowsPerRound * arrowValues.last;

  static MatchCumulativeParams parse(
    Map<String, Object?> j,
    String path,
    List<ParamError> out,
  ) {
    final arrowValues = (j['arrow_values'] as List).cast<int>();
    checkArrowValues(arrowValues, '$path.arrow_values', out);
    if (j['entry_mode'] == 'double') {
      out.add(ParamError('$path.entry_mode', 'not_enabled_in_v1', 'double entry is after v1'));
    }
    final pw = j['protest_window'] as Map<String, Object?>?;
    return MatchCumulativeParams(
      rounds: j['rounds'] as int,
      arrowsPerRound: j['arrows_per_round'] as int,
      arrowValues: arrowValues,
      input: j['input'] as String,
      entryMode: j['entry_mode'] as String,
      shootoff: parseShootoff(j['shootoff'] as List<Object?>, '$path.shootoff', out),
      endTimeS: j['end_time_s'] as int?,
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}
```

- [ ] **Step 5: Реализовать параметры сетки, командного зачёта и конвейера**

`packages/core/lib/src/formats/bracket_params.dart`:
```dart
import '../schema/field_spec.dart';
import 'match_params.dart';
import 'param_error.dart';
import 'protest_window.dart';

const UnionSpec bracketSizeSpec = UnionSpec('kind', {
  'fixed': ObjectSpec(required: {'size': IntSpec(min: 2, max: 1024)}),
  'rule': ObjectSpec(required: {
    'rule': ListSpec(
      ObjectSpec(
        required: {'size': IntSpec(min: 2, max: 1024)},
        optional: {
          'lt': IntSpec(min: 1, max: 100000),
          'lte': IntSpec(min: 1, max: 100000),
        },
      ),
      minItems: 1,
      maxItems: 10,
    ),
  }),
});

const ObjectSpec bracketSpec = ObjectSpec(
  required: {
    'bracket_size': bracketSizeSpec,
    'third_place': BoolSpec(),
    'byes': EnumSpec(['top_seeds']),
    'dsq_effect': EnumSpec(['forfeit_remaining', 'annul_all']),
    'match': ObjectSpec(required: {
      // v1: только match.cumulative@1; match.sets — после v1 (§11).
      'format': EnumSpec(['match.cumulative@1']),
      'params': matchCumulativeSpec,
    }),
  },
  optional: {'protest_window': protestWindowSpec},
);

sealed class BracketSize {
  const BracketSize();

  /// Размер сетки для [participants] участников квалификации (§4.2).
  int resolve(int participants);
}

final class FixedBracketSize extends BracketSize {
  final int size;
  const FixedBracketSize(this.size);

  @override
  int resolve(int participants) => size;
}

final class SizeRule {
  final int size;
  final int? lt;
  final int? lte;
  const SizeRule({required this.size, this.lt, this.lte});

  bool matches(int n) =>
      (lt != null && n < lt!) || (lte != null && n <= lte!) || (lt == null && lte == null);
}

final class RuleBracketSize extends BracketSize {
  final List<SizeRule> rules;
  const RuleBracketSize(this.rules);

  @override
  int resolve(int participants) => rules.firstWhere((r) => r.matches(participants)).size;
}

final class BracketParams {
  final BracketSize size;
  final bool thirdPlace;
  final String dsqEffect;
  final MatchCumulativeParams match;
  final ProtestWindow? protestWindow;

  const BracketParams({
    required this.size,
    required this.thirdPlace,
    required this.dsqEffect,
    required this.match,
    this.protestWindow,
  });

  static bool _isPowerOfTwo(int n) => n >= 2 && (n & (n - 1)) == 0;

  static BracketParams parse(Map<String, Object?> j, String path, List<ParamError> out) {
    final sj = j['bracket_size'] as Map<String, Object?>;
    final BracketSize size;
    if (sj['kind'] == 'fixed') {
      final s = sj['size'] as int;
      if (!_isPowerOfTwo(s)) {
        out.add(ParamError('$path.bracket_size.size', 'semantic', 'size must be a power of two'));
      }
      size = FixedBracketSize(s);
    } else {
      final rules = [
        for (final r in (sj['rule'] as List).cast<Map<String, Object?>>())
          SizeRule(size: r['size'] as int, lt: r['lt'] as int?, lte: r['lte'] as int?),
      ];
      final last = rules.last;
      if (last.lt != null || last.lte != null) {
        out.add(ParamError('$path.bracket_size.rule', 'semantic', 'last rule must be a catch-all'));
      }
      for (var i = 0; i < rules.length; i++) {
        final r = rules[i];
        if (!_isPowerOfTwo(r.size)) {
          out.add(ParamError('$path.bracket_size.rule[$i].size', 'semantic', 'size must be a power of two'));
        }
        if (i < rules.length - 1 && (r.lt == null) == (r.lte == null)) {
          out.add(ParamError('$path.bracket_size.rule[$i]', 'semantic', 'exactly one of lt/lte'));
        }
      }
      size = RuleBracketSize(rules);
    }
    final mj = j['match'] as Map<String, Object?>;
    final pw = j['protest_window'] as Map<String, Object?>?;
    return BracketParams(
      size: size,
      thirdPlace: j['third_place'] as bool,
      dsqEffect: j['dsq_effect'] as String,
      match: MatchCumulativeParams.parse(
        mj['params'] as Map<String, Object?>,
        '$path.match.params',
        out,
      ),
      protestWindow: pw == null ? null : ProtestWindow.fromJson(pw),
    );
  }
}
```

`packages/core/lib/src/formats/team_params.dart`:
```dart
import '../schema/field_spec.dart';
import 'param_error.dart';

const ObjectSpec teamStandingSpec = ObjectSpec(
  required: {
    'group_by': EnumSpec(['delegation', 'country']),
    'mode': EnumSpec(['medals', 'points_by_place']),
  },
  optional: {
    'points': ListSpec(IntSpec(min: 0, max: 10000), minItems: 1, maxItems: 1024),
    'best_n': IntSpec(min: 1, max: 100),
  },
);

/// aggregate.team_standing@1. `medals` — зачёт по золоту/серебру/бронзе
/// (так считал старый TV-экран); `points_by_place` — очки по таблице мест.
final class TeamStandingParams {
  final String groupBy;
  final String mode;
  final List<int>? points;
  final int? bestN;
  const TeamStandingParams({
    required this.groupBy,
    required this.mode,
    this.points,
    this.bestN,
  });

  static TeamStandingParams parse(Map<String, Object?> j, List<ParamError> out) {
    final mode = j['mode'] as String;
    final points = (j['points'] as List?)?.cast<int>();
    if (mode == 'points_by_place' && points == null) {
      out.add(const ParamError(r'$.points', 'semantic', 'points_by_place requires points'));
    }
    if (mode == 'medals' && points != null) {
      out.add(const ParamError(r'$.points', 'semantic', 'medals mode does not take points'));
    }
    if (mode == 'medals' && j.containsKey('best_n')) {
      out.add(const ParamError(r'$.best_n', 'semantic', 'medals mode does not take best_n'));
    }
    return TeamStandingParams(
      groupBy: j['group_by'] as String,
      mode: mode,
      points: points,
      bestN: j['best_n'] as int?,
    );
  }
}
```

`packages/core/lib/src/formats/discipline_params.dart`:
```dart
import '../schema/field_spec.dart';
import 'bracket_params.dart';
import 'param_error.dart';
import 'qualification_params.dart';

const ObjectSpec disciplineSpec = ObjectSpec(required: {
  'stages': ListSpec(
    UnionSpec('format', {
      'qualification.ends@1': ObjectSpec(
        required: {'params': qualificationSpec},
        optional: {
          'advance': ObjectSpec(required: {
            'count_from': EnumSpec(['bracket_size']),
            'boundary_tie': EnumSpec(['resolve']),
          }),
        },
      ),
      'bracket.single_elimination@1': ObjectSpec(required: {'params': bracketSpec}),
    }),
    minItems: 1,
    maxItems: 2,
  ),
});

/// Конвейер этапов дисциплины (§4.1). v1: квалификация, опционально сетка.
final class DisciplineParams {
  final QualificationParams qualification;
  final BracketParams? bracket;
  const DisciplineParams({required this.qualification, this.bracket});

  static DisciplineParams parse(Map<String, Object?> j, List<ParamError> out) {
    final stages = (j['stages'] as List).cast<Map<String, Object?>>();
    final first = stages.first;
    if (first['format'] != 'qualification.ends@1') {
      out.add(const ParamError(r'$.stages[0].format', 'semantic', 'first stage must be qualification'));
    }
    final second = stages.length > 1 ? stages[1] : null;
    if (second != null && second['format'] != 'bracket.single_elimination@1') {
      out.add(const ParamError(r'$.stages[1].format', 'semantic', 'second stage must be a bracket'));
    }
    final hasAdvance = first.containsKey('advance');
    if (second != null && !hasAdvance) {
      out.add(const ParamError(r'$.stages[0].advance', 'semantic', 'qualification must advance into the bracket'));
    }
    if (second == null && hasAdvance) {
      out.add(const ParamError(r'$.stages[0].advance', 'semantic', 'advance without a bracket stage'));
    }
    // Разбираем параметры только если формат этапа ожидаемый — иначе
    // ошибка уже записана выше.
    final qual = first['format'] == 'qualification.ends@1'
        ? QualificationParams.parse(
            first['params'] as Map<String, Object?>, r'$.stages[0].params', out)
        : null;
    final bracket = second != null && second['format'] == 'bracket.single_elimination@1'
        ? BracketParams.parse(
            second['params'] as Map<String, Object?>, r'$.stages[1].params', out)
        : null;
    return DisciplineParams(
      qualification: qual ?? const QualificationParams(
        ends: 1, arrowsPerEnd: 1, arrowValues: [0], input: 'per_arrow',
        entryMode: 'single', tiebreak: [TotalTb()],
      ),
      bracket: bracket,
    );
  }
}
```
(Заглушка `QualificationParams` при ошибочном первом этапе никогда не попадает наружу: при любой ошибке `parseDisciplineParams` возвращает `ParamsInvalid`.)

`packages/core/lib/src/formats/registry.dart`:
```dart
import '../util/canonical_json.dart';
import 'discipline_params.dart';
import 'param_error.dart';
import 'team_params.dart';

ParamsResult<T> _parse<T>(
  Object? json,
  List<String> Function(Object?) schema,
  T Function(Map<String, Object?>, List<ParamError>) build,
) {
  final schemaErrors = schema(json);
  if (schemaErrors.isNotEmpty) {
    return ParamsInvalid([for (final s in schemaErrors) ParamError.fromSchema(s)]);
  }
  final out = <ParamError>[];
  final value = build(json! as Map<String, Object?>, out);
  return out.isEmpty ? ParamsOk(value) : ParamsInvalid(out);
}

/// Основная проверка параметров дисциплины (§4.4): схема, затем смысл.
ParamsResult<DisciplineParams> parseDisciplineParams(Object? json) =>
    _parse(json, disciplineSpec.validate, DisciplineParams.parse);

ParamsResult<TeamStandingParams> parseTeamStandingParams(Object? json) =>
    _parse(json, teamStandingSpec.validate, TeamStandingParams.parse);

/// Значение для `params_validated_hash` (§3.3).
String paramsHash(Object? json) => digestOf(json);

/// Страховочные схемы для pg_jsonschema (§4.4).
Map<String, Object?> exportParamSchemas() => {
      'discipline@1': disciplineSpec.toJsonSchema(),
      'aggregate.team_standing@1': teamStandingSpec.toJsonSchema(),
    };
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/formats/param_error.dart';
export 'src/formats/shootoff.dart';
export 'src/formats/protest_window.dart';
export 'src/formats/qualification_params.dart';
export 'src/formats/match_params.dart';
export 'src/formats/bracket_params.dart';
export 'src/formats/team_params.dart';
export 'src/formats/discipline_params.dart';
export 'src/formats/registry.dart';
```

- [ ] **Step 6: Прогнать тесты параметров**

Run: `dart test -p vm,chrome test/formats/params_test.dart`
Expected: PASS. Если тест «closest_to_center must be the last…» показывает ошибки в другом порядке — порядок задаёт `parseShootoff` (сначала проверка фазы, затем её значений) и итерация по фазам; исправлять реализацию, а не тест.

- [ ] **Step 7: Снимок схем параметров**

В `tool/export_schemas.dart` после записи схем событий добавить:
```dart
  File('$outDir/param_schemas.json')
      .writeAsStringSync(canonicalJson(exportParamSchemas()));
```
В `test/events/schema_snapshot_test.dart` добавить тест:
```dart
  test('param schema snapshot is up to date', () {
    final goldenParams = File('test/golden/param_schemas.json').readAsStringSync();
    expect(canonicalJson(exportParamSchemas()), goldenParams);
  });
```
Run: `dart run tool/export_schemas.dart test/golden; dart test -p vm test/events/schema_snapshot_test.dart`
Expected: PASS.

- [ ] **Step 8: Commit**

```bash
git add packages/core
git commit -m "feat(core): format params, discipline pipeline and params validation"
```

---

### Task 6: Черновики пресетов ALTYN ORDA

**Files:**
- Create: `packages/core/lib/src/presets/altyn_orda.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/presets/altyn_orda_test.dart`

**Interfaces:**
- Consumes: `parseDisciplineParams` (Task 5).
- Produces: `final class PresetDraft {String key; Map<String, String> name; Map<String, Object?> params; bool frozen; List<String> openQuestions}`; `List<PresetDraft> altynOrdaPresetDrafts` (ключи `puta`, `qalqan`, `jamby`).

Значения — строго таблица §4.7 спецификации. `frozen: false`: версия @1 фиксируется только после precheck и закрытия вопросов §10 (1, 2, 3, 4, 5a). Способ ввода: Пута и Жамбы — `per_arrow`, Қалқан — `end_total` (так вводили в старой системе); подтверждение этого — открытый вопрос `input_mode`, записан в `openQuestions`.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/presets/altyn_orda_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

DisciplineParams parsed(String key) {
  final p = altynOrdaPresetDrafts.firstWhere((d) => d.key == key);
  final r = parseDisciplineParams(p.params);
  if (r is ParamsInvalid<DisciplineParams>) fail('$key: ${r.errors}');
  return (r as ParamsOk<DisciplineParams>).value;
}

void main() {
  test('three drafts, none frozen, all with open questions', () {
    expect(altynOrdaPresetDrafts.map((d) => d.key), ['puta', 'qalqan', 'jamby']);
    for (final d in altynOrdaPresetDrafts) {
      expect(d.frozen, isFalse);
      expect(d.openQuestions, isNotEmpty);
    }
  });

  test('qualification matches spec 4.7', () {
    final puta = parsed('puta').qualification;
    final qalqan = parsed('qalqan').qualification;
    final jamby = parsed('jamby').qualification;
    expect([puta.ends, puta.arrowsPerEnd, puta.endTimeS], [7, 9, 180]);
    expect([qalqan.ends, qalqan.arrowsPerEnd, qalqan.endTimeS], [7, 9, 180]);
    expect([jamby.ends, jamby.arrowsPerEnd, jamby.endTimeS], [5, 5, 100]);
    for (final q in [puta, qalqan, jamby]) {
      expect(q.arrowValues, [0, 1]);
      expect(q.tiebreak.whereType<CountEndValueTb>(), isEmpty, reason: 'no countback');
      expect(q.tiebreak.whereType<CountArrowValueTb>(), isEmpty);
    }
  });

  test('bracket: fixed 32, third place, annul_all, 30 min from match end', () {
    for (final key in ['puta', 'qalqan', 'jamby']) {
      final b = parsed(key).bracket!;
      expect((b.size as FixedBracketSize).size, 32);
      expect(b.thirdPlace, isTrue);
      expect(b.dsqEffect, 'annul_all');
      expect(b.protestWindow!.durationS, 1800);
      expect(b.protestWindow!.anchor, 'match_completed');
      expect(b.match.rounds, 3);
    }
    expect(parsed('puta').bracket!.match.arrowsPerRound, 9);
    expect(parsed('jamby').bracket!.match.arrowsPerRound, 5);
  });

  test('shootoff phases per discipline', () {
    final puta = parsed('puta').bracket!.match.shootoff;
    expect((puta[0] as ArrowsPhase).arrows, 9);
    expect((puta[1] as ArrowsPhase).arrows, 1);
    expect((puta[2] as ClosestToCenterPhase).measure, 'mm');
    final qalqan = parsed('qalqan').bracket!.match.shootoff;
    expect((qalqan[2] as ClosestToCenterPhase).measure, 'judged');
    final jamby = parsed('jamby').bracket!.match.shootoff;
    expect(jamby, hasLength(2));
    expect((jamby[0] as ArrowsPhase).arrows, 5);
    expect((jamby[1] as ArrowsPhase).arrowValues, [0, 1, 2, 3, 4, 5]);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/presets/altyn_orda_test.dart`
Expected: FAIL — `altynOrdaPresetDrafts` не определён.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/presets/altyn_orda.dart`:
```dart
/// Черновики системных пресетов ALTYN ORDA (§4.7). НЕ зафиксированы:
/// @1 фиксируется после precheck (§7.2) и закрытия вопросов §10.
final class PresetDraft {
  final String key;
  final Map<String, String> name;
  final Map<String, Object?> params;
  final bool frozen;
  final List<String> openQuestions;
  const PresetDraft({
    required this.key,
    required this.name,
    required this.params,
    required this.openQuestions,
    this.frozen = false,
  });
}

const _binary = [0, 1];

Map<String, Object?> _discipline({
  required int ends,
  required int arrows,
  required String input,
  required int endTimeS,
  required List<Object?> shootoff,
}) =>
    {
      'stages': [
        {
          'format': 'qualification.ends@1',
          'params': {
            'ends': ends,
            'arrows_per_end': arrows,
            'arrow_values': _binary,
            'input': input,
            'entry_mode': 'single',
            // Без countback и без порядка по фамилии: оставшиеся равенства,
            // влияющие на посев/отбор, разрешает только tie.resolved.
            'tiebreak': [
              {'kind': 'total'},
              {'kind': 'shootoff'},
            ],
            'end_time_s': endTimeS,
          },
          'advance': {'count_from': 'bracket_size', 'boundary_tie': 'resolve'},
        },
        {
          'format': 'bracket.single_elimination@1',
          'params': {
            'bracket_size': {'kind': 'fixed', 'size': 32},
            'third_place': true,
            'byes': 'top_seeds',
            'dsq_effect': 'annul_all',
            'protest_window': {'duration_s': 1800, 'anchor': 'match_completed'},
            'match': {
              'format': 'match.cumulative@1',
              'params': {
                'rounds': 3,
                'arrows_per_round': arrows,
                'arrow_values': _binary,
                'input': input,
                'entry_mode': 'single',
                'end_time_s': endTimeS,
                'shootoff': shootoff,
              },
            },
          },
        },
      ],
    };

const _common = ['10.1', '10.3', '10.4', '10.5a', 'input_mode'];

final List<PresetDraft> altynOrdaPresetDrafts = [
  PresetDraft(
    key: 'puta',
    name: const {'kk': 'Пута', 'ru': 'Пута', 'en': 'Puta'},
    params: _discipline(
      ends: 7,
      arrows: 9,
      input: 'per_arrow',
      endTimeS: 180,
      shootoff: [
        {'kind': 'arrows', 'arrows': 9, 'arrow_values': _binary},
        {'kind': 'arrows', 'arrows': 1, 'arrow_values': _binary},
        {'kind': 'closest_to_center', 'measure': 'mm'},
      ],
    ),
    openQuestions: _common,
  ),
  PresetDraft(
    key: 'qalqan',
    name: const {'kk': 'Қалқан', 'ru': 'Калкан', 'en': 'Qalqan'},
    params: _discipline(
      ends: 7,
      arrows: 9,
      input: 'end_total',
      endTimeS: 180,
      shootoff: [
        {'kind': 'arrows', 'arrows': 9, 'arrow_values': _binary},
        {'kind': 'arrows', 'arrows': 1, 'arrow_values': _binary},
        {'kind': 'closest_to_center', 'measure': 'judged'},
      ],
    ),
    openQuestions: _common,
  ),
  PresetDraft(
    key: 'jamby',
    name: const {'kk': 'Жамбы', 'ru': 'Жамбы', 'en': 'Jamby'},
    params: _discipline(
      ends: 5,
      arrows: 5,
      input: 'per_arrow',
      endTimeS: 100,
      // Фаза 2 — по мишени Орта Азия (зоны 5–1, промах 0). Что после неё
      // при новом равенстве — открытый вопрос 10.2: фазы кончаются, ядро
      // ставит shootoff_exhausted и ждёт shootoff.judged.
      shootoff: [
        {'kind': 'arrows', 'arrows': 5, 'arrow_values': _binary},
        {'kind': 'arrows', 'arrows': 1, 'arrow_values': [0, 1, 2, 3, 4, 5]},
      ],
    ),
    openQuestions: [..._common, '10.2'],
  ),
];
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/presets/altyn_orda.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/presets/altyn_orda_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): ALTYN ORDA preset drafts (not frozen)"
```

---

### Task 7: Порядок событий, значения, книга значений по субъектам

**Files:**
- Create: `packages/core/lib/src/scoring/event_order.dart`, `score_value.dart`, `subject.dart`, `ledger.dart` (в `packages/core/lib/src/scoring/`)
- Create: `packages/core/lib/src/stage/flags.dart`, `packages/core/lib/src/stage/entry_status.dart`
- Create: `packages/core/test/support/event_builder.dart` (общий помощник тестов для Task 7–15)
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/scoring/event_order_test.dart`, `packages/core/test/scoring/ledger_test.dart`

**Interfaces:**
- Consumes: `Event` (Task 4), `stableSorted` (Task 1).
- Produces:
  - `List<Event> orderEvents(Iterable<Event> events)` — дедупликация по `eventId` (первое вхождение) и порядок §5.2: событие этапа k имеет ключ `(k, 0)`, событие единицы — `(stageEventNoSeen ?? 0, 1, unitId ?? '', unitEventNo ?? 0)`.
  - `sealed class ScoreValue {int get total}`; `ArrowsValue(List<int?> arrows)`; `TotalValue(int total)`; `ScoreValue parseValue(Map<String, Object?> j)`; `bool sameValue(ScoreValue a, ScoreValue b)`; `bool isComplete(ScoreValue v, int arrows)`; `String? checkValue(ScoreValue v, {required int arrows, required List<int> allowed})` → `null` | `too_many_arrows` | `arrow_value_not_allowed` | `total_out_of_range`.
  - `sealed class SubjectKey {String get key}`; `EndSubject(entryId, end)` → `end:<entry>:<end>`; `RoundSubject(matchId, round, side, entryId)` → `round:<match>:<round>:<side>`; `ShootoffSubject(matchId, side, entryId, phase)` → `so:<match>:<side>:<phase>`; `SubjectKey parseSubject(Map<String, Object?> j)`.
  - `final class Candidate {String eventId; String author; ScoreValue value; String? entryId; String? invalidReason}`.
  - `final class SubjectEntry {SubjectKey subject; List<Candidate> candidates; bool get submitted; bool get conflict; bool get invalid; ScoreValue? get value; Set<String> get entryIds}`.
  - `typedef ValueValidator = String? Function(SubjectKey subject, ScoreValue value)`.
  - `final class SubjectLedger {SubjectLedger(ValueValidator validator); void apply(Event e); SubjectEntry? operator [](String key); List<SubjectEntry> get subjects; List<String> get orphanEventIds}` — обрабатывает только `score.entered|submitted|corrected|voided`, остальное игнорирует.
  - `final class StageFlag {String code; String ref; Map<String, Object?> toJson()}`; `abstract final class FlagCode` с константами `scoreConflict, invalidValue, tieUnresolved, tieResolutionStale, tieOrderContradictsScore, bracketConflict, matchCompletionMissing, matchCompletionInvalid, shootoffExhausted, legacyNoScore`; `List<StageFlag> sortedFlags(Iterable<StageFlag>)`.
  - `enum EntryStatus {active, dns, withdrawn, dsq}` + `EntryStatus.parse(String)`.
  - Тестовый `EventBuilder` (см. Step 1).

Правила книги (§2.6):
- `score.entered` заменяет предыдущий кандидат **того же** `effectiveAuthor` по этому субъекту.
- Кандидаты разных авторов с разными значениями — конфликт, с одинаковыми — не конфликт.
- `score.corrected(supersedes X)` — авторитетная замена: кандидаты субъекта X становятся `[новое значение]`.
- `score.voided(supersedes X)` убирает X: кандидата, если X — ввод; отметку `submitted`, если X — `score.submitted`.
- Ссылка `supersedes` на неизвестное событие попадает в `orphanEventIds`.
- Негодное значение хранится с `invalidReason` и не входит в `value`.

- [ ] **Step 1: Создать тестовый помощник**

`packages/core/test/support/event_builder.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';

Map<String, Object?> endSubject(String entry, int end) =>
    {'subject': 'end', 'entry_id': entry, 'end': end};

Map<String, Object?> roundSubject(String match, int round, int side, String entry) =>
    {'subject': 'round', 'match_id': match, 'round': round, 'side': side, 'entry_id': entry};

Map<String, Object?> shootoffSubject(String match, int side, String entry, int phase) =>
    {'subject': 'shootoff', 'match_id': match, 'side': side, 'entry_id': entry, 'phase': phase};

Map<String, Object?> arrows(List<int?> a) => {'kind': 'arrows', 'arrows': a};
Map<String, Object?> total(int t) => {'kind': 'total', 'total': t};

/// Строит события с корректными счётчиками, как их выставил бы триггер
/// приёма: unit_event_no по единице, stage_event_no по этапу,
/// stage_event_no_seen — текущий счётчик этапа.
final class EventBuilder {
  EventBuilder({this.stageId = 'stage-1'});

  final String stageId;
  int _seq = 0;
  int _stageNo = 0;
  final Map<String, int> _unitNo = {};

  String _id() => 'ev-${(++_seq).toString().padLeft(5, '0')}';

  Event unit(
    String type,
    String unitId,
    Map<String, Object?> payload, {
    String author = 'judge-1',
    String? onBehalfOf,
    String? supersedes,
    String source = 'device',
  }) {
    final n = (_unitNo[unitId] ?? 0) + 1;
    _unitNo[unitId] = n;
    return Event(
      eventId: _id(),
      type: type,
      stageId: stageId,
      unitId: unitId,
      authorPersonId: author,
      onBehalfOfPersonId: onBehalfOf,
      source: source,
      supersedesEventId: supersedes,
      unitEventNo: n,
      stageEventNoSeen: _stageNo,
      effectiveAtMs: _seq * 1000,
      payload: payload,
    );
  }

  Event stage(String type, Map<String, Object?> payload, {String author = 'head-1'}) {
    _stageNo++;
    final id = _id();
    return Event(
      eventId: id,
      type: type,
      stageId: stageId,
      authorPersonId: author,
      source: 'device',
      stageEventNo: _stageNo,
      effectiveAtMs: _seq * 1000,
      payload: payload,
    );
  }

  // --- квалификация
  Event endArrows(String entry, int end, List<int?> a, {String author = 'judge-1'}) =>
      unit('score.entered', 'u:end:$entry:$end',
          {'subject': endSubject(entry, end), 'value': arrows(a)}, author: author);

  Event endTotal(String entry, int end, int t, {String author = 'judge-1'}) =>
      unit('score.entered', 'u:end:$entry:$end',
          {'subject': endSubject(entry, end), 'value': total(t)}, author: author);

  Event endSubmit(String entry, int end, {String author = 'judge-1'}) =>
      unit('score.submitted', 'u:end:$entry:$end', {'subject': endSubject(entry, end)},
          author: author);

  /// Полный подход: ввод + submit.
  List<Event> end(String entry, int end, List<int?> a, {String author = 'judge-1'}) =>
      [endArrows(entry, end, a, author: author), endSubmit(entry, end, author: author)];

  // --- исправления
  Event correct(Event target, Map<String, Object?> value, {String author = 'head-1'}) =>
      unit('score.corrected', target.unitId!, {'value': value, 'reason_code': 'protest_upheld'},
          author: author, supersedes: target.eventId);

  Event voidEvent(Event target, {String author = 'head-1'}) =>
      unit('score.voided', target.unitId!, {'reason_code': 'entered_by_mistake'},
          author: author, supersedes: target.eventId);

  // --- дуэль
  Event roundArrows(String match, int round, int side, String entry, List<int?> a,
          {String author = 'judge-1'}) =>
      unit('score.entered', 'u:round:$match:$round:$side',
          {'subject': roundSubject(match, round, side, entry), 'value': arrows(a)},
          author: author);

  Event roundSubmit(String match, int round, int side, String entry,
          {String author = 'judge-1'}) =>
      unit('score.submitted', 'u:round:$match:$round:$side',
          {'subject': roundSubject(match, round, side, entry)}, author: author);

  /// Раунд: ввод + submit для одной стороны.
  List<Event> round(String match, int round, int side, String entry, List<int?> a) =>
      [roundArrows(match, round, side, entry, a), roundSubmit(match, round, side, entry)];

  List<Event> shootoff(String match, int side, String entry, int phase, List<int?> a) => [
        unit('score.entered', 'u:so:$match:$side:$phase',
            {'subject': shootoffSubject(match, side, entry, phase), 'value': arrows(a)}),
        unit('score.submitted', 'u:so:$match:$side:$phase',
            {'subject': shootoffSubject(match, side, entry, phase)}),
      ];

  Event matchCompleted(String match, {String author = 'judge-1'}) =>
      unit('match.completed', 'u:match:$match', {'match_id': match}, author: author);

  Event measured(String match, int side, String entry, int mm) => unit(
      'shootoff.measured', 'u:match:$match',
      {'match_id': match, 'side': side, 'entry_id': entry, 'distance_mm': mm});

  Event judged(String match, int winnerSide) => unit('shootoff.judged', 'u:match:$match',
      {'match_id': match, 'winner_side': winnerSide, 'reason_code': 'closest_to_center'},
      author: 'head-1');

  // --- события этапа
  Event statusChanged(String entry, String status) => stage('entry.status_changed',
      {'entry_id': entry, 'status': status, 'reason_code': 'test'});

  Event tieResolved(List<Map<String, Object?>> groups) =>
      stage('tie.resolved', {'groups': groups});

  Event override(String match, int side, String? entry) => stage('bracket.override',
      {'match_id': match, 'side': side, 'entry_id': entry, 'reason_code': 'jury_decision'});

  Event seedSwap(int a, int b) =>
      stage('seed.swapped', {'seed_a': a, 'seed_b': b, 'reason_code': 'jury_decision'});

  Event legacyResult(String match, String winner) =>
      stage('match.legacy_result', {'match_id': match, 'winner_entry_id': winner});
}

Map<String, Object?> tieGroup(String key, List<String> members, List<String> order,
        {String method = 'shootoff'}) =>
    {'group_key': key, 'members': members, 'order': order, 'method': method, 'reason_code': 'test'};
```

- [ ] **Step 2: Написать падающие тесты**

`packages/core/test/scoring/event_order_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

void main() {
  test('stage event k goes after unit events that saw k-1 and before those that saw k', () {
    final b = EventBuilder();
    final e1 = b.endArrows('a', 1, [1]); // seen 0
    final s1 = b.statusChanged('a', 'dns'); // stage 1
    final e2 = b.endArrows('b', 1, [1]); // seen 1
    final e3 = b.endArrows('a', 2, [0]); // seen 1
    final ordered = orderEvents([e3, s1, e2, e1]);
    expect(ordered.map((e) => e.eventId), [e1, s1, e3, e2].map((e) => e.eventId));
  });

  test('events of one unit keep unit_event_no order; duplicates dropped', () {
    final b = EventBuilder();
    final x1 = b.endArrows('a', 1, [1]);
    final x2 = b.endArrows('a', 1, [0]);
    final ordered = orderEvents([x2, x1, x2]);
    expect(ordered.map((e) => e.eventId), [x1.eventId, x2.eventId]);
  });
}
```

`packages/core/test/scoring/ledger_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

String? validator(SubjectKey s, ScoreValue v) =>
    checkValue(v, arrows: 3, allowed: const [0, 1]);

SubjectLedger ledgerOf(List<Event> events) {
  final l = SubjectLedger(validator);
  for (final e in orderEvents(events)) {
    l.apply(e);
  }
  return l;
}

void main() {
  const key = 'end:a:1';

  test('re-entry by the same author replaces; submit marks submitted', () {
    final b = EventBuilder();
    final l = ledgerOf([
      b.endArrows('a', 1, [1, null, null]),
      b.endArrows('a', 1, [1, 1, 0]),
      b.endSubmit('a', 1),
    ]);
    final s = l[key]!;
    expect(s.candidates, hasLength(1));
    expect(s.value!.total, 2);
    expect(isComplete(s.value!, 3), isTrue);
    expect(s.submitted, isTrue);
    expect(s.conflict, isFalse);
  });

  test('two authors: different values conflict, equal values do not', () {
    final b = EventBuilder();
    final diff = ledgerOf([
      b.endArrows('a', 1, [1, 1, 1]),
      b.endArrows('a', 1, [1, 1, 0], author: 'judge-2'),
    ])[key]!;
    expect(diff.conflict, isTrue);
    expect(diff.value, isNull);

    final b2 = EventBuilder();
    final same = ledgerOf([
      b2.endArrows('a', 1, [1, 0, 1]),
      b2.endArrows('a', 1, [1, 0, 1], author: 'judge-2'),
    ])[key]!;
    expect(same.conflict, isFalse);
    expect(same.value!.total, 2);
  });

  test('paper entry counts as the named judge', () {
    final b = EventBuilder();
    final l = ledgerOf([
      b.endArrows('a', 1, [1, 1, 1]),
      b.unit('score.entered', 'u:end:a:1',
          {'subject': endSubject('a', 1), 'value': arrows([0, 0, 0])},
          author: 'head-1', onBehalfOf: 'judge-1', source: 'paper'),
    ]);
    expect(l[key]!.candidates, hasLength(1));
    expect(l[key]!.value!.total, 0);
  });

  test('correction resolves a conflict authoritatively', () {
    final b = EventBuilder();
    final first = b.endArrows('a', 1, [1, 1, 1]);
    final l = ledgerOf([
      first,
      b.endArrows('a', 1, [0, 0, 0], author: 'judge-2'),
      b.correct(first, total(2)),
    ]);
    expect(l[key]!.conflict, isFalse);
    expect(l[key]!.value!.total, 2);
  });

  test('void removes a value or a submit', () {
    final b = EventBuilder();
    final entered = b.endArrows('a', 1, [1, 1, 1]);
    final submit = b.endSubmit('a', 1);
    final l = ledgerOf([entered, submit, b.voidEvent(submit), b.voidEvent(entered)]);
    expect(l[key]!.submitted, isFalse);
    expect(l[key]!.value, isNull);
  });

  test('invalid values are kept but not counted; orphans are reported', () {
    final b = EventBuilder();
    final bogus = b.endArrows('zzz', 9, [1]);
    final l = ledgerOf([
      b.endArrows('a', 1, [2, 1, 1]),
      b.endArrows('a', 2, [1, 1, 1, 1]),
      b.correct(bogus, total(1)), // bogus не в журнале → orphan
    ]);
    expect(l[key]!.invalid, isTrue);
    expect(l[key]!.value, isNull);
    expect(l[key]!.candidates.single.invalidReason, 'arrow_value_not_allowed');
    expect(l['end:a:2']!.candidates.single.invalidReason, 'too_many_arrows');
    expect(l.orphanEventIds, hasLength(1));
  });

  test('round subjects remember which entry the scores were entered for', () {
    final b = EventBuilder();
    final l = ledgerOf([b.roundArrows('m1', 1, 2, 'e7', [1, 0, 1])]);
    expect(l['round:m1:1:2']!.entryIds, {'e7'});
  });
}
```

- [ ] **Step 3: Запустить — убедиться, что падают**

Run: `dart test -p vm test/scoring`
Expected: FAIL — `orderEvents`, `SubjectLedger` не определены.

- [ ] **Step 4: Реализовать флаги, статусы и порядок**

`packages/core/lib/src/stage/flags.dart`:
```dart
import '../util/stable_sort.dart';

abstract final class FlagCode {
  static const scoreConflict = 'score_conflict';
  static const invalidValue = 'invalid_value';
  static const tieUnresolved = 'tie_unresolved';
  static const tieResolutionStale = 'tie_resolution_stale';
  static const bracketConflict = 'bracket_conflict';
  static const matchCompletionMissing = 'match_completion_missing';
  static const matchCompletionInvalid = 'match_completion_invalid';
  static const shootoffExhausted = 'shootoff_exhausted';

  /// Порядок в tie.resolved(method: shootoff) противоречит записанному
  /// в нём же счёту перестрелки (у стоящего ниже счёт больше).
  static const tieOrderContradictsScore = 'tie_order_contradicts_score';

  /// Неблокирующая пометка (идёт в notes, не во flags).
  static const legacyNoScore = 'legacy_no_score';
}

/// Флаг этапа (§2.8). Блокирующие флаги запрещают stage.validated.
final class StageFlag {
  final String code;

  /// Ключ субъекта, группы, матча или id события.
  final String ref;
  const StageFlag(this.code, this.ref);

  Map<String, Object?> toJson() => {'code': code, 'ref': ref};

  @override
  String toString() => '$code($ref)';
}

List<StageFlag> sortedFlags(Iterable<StageFlag> flags) {
  final seen = <String>{};
  final unique = [
    for (final f in flags)
      if (seen.add('${f.code}\u0000${f.ref}')) f,
  ];
  return stableSorted(unique, (a, b) {
    final c = a.code.compareTo(b.code);
    return c != 0 ? c : a.ref.compareTo(b.ref);
  });
}
```

`packages/core/lib/src/stage/entry_status.dart`:
```dart
enum EntryStatus {
  active,
  dns,
  withdrawn,
  dsq;

  static EntryStatus parse(String s) => EntryStatus.values.byName(s);
}
```

`packages/core/lib/src/scoring/event_order.dart`:
```dart
import '../events/event.dart';
import '../util/stable_sort.dart';

/// Порядок свёртки (§5.2): событие этапа k — после событий единиц,
/// видевших k-1, и до видевших k; внутри единицы — по unit_event_no;
/// между разными единицами — детерминированно по unit_id (итог от этого
/// порядка не зависит — проверяется свойствами в Task 15).
List<Event> orderEvents(Iterable<Event> events) {
  final seen = <String>{};
  final unique = <Event>[
    for (final e in events)
      if (seen.add(e.eventId)) e,
  ];
  return stableSorted(unique, _compare);
}

int _compare(Event a, Event b) {
  final ma = a.stageEventNo ?? (a.stageEventNoSeen ?? 0);
  final mb = b.stageEventNo ?? (b.stageEventNoSeen ?? 0);
  if (ma != mb) return ma.compareTo(mb);
  final ca = a.isStageEvent ? 0 : 1;
  final cb = b.isStageEvent ? 0 : 1;
  if (ca != cb) return ca.compareTo(cb);
  final ua = a.unitId ?? '';
  final ub = b.unitId ?? '';
  final u = ua.compareTo(ub);
  if (u != 0) return u;
  return (a.unitEventNo ?? 0).compareTo(b.unitEventNo ?? 0);
}
```

- [ ] **Step 5: Реализовать значения, субъекты и книгу**

`packages/core/lib/src/scoring/score_value.dart`:
```dart
sealed class ScoreValue {
  const ScoreValue();
  int get total;
  Map<String, Object?> toJson();
}

/// Постреловой ввод; null — стрела ещё не выпущена (частичный подход).
final class ArrowsValue extends ScoreValue {
  final List<int?> arrows;
  const ArrowsValue(this.arrows);

  @override
  int get total {
    var t = 0;
    for (final a in arrows) {
      if (a != null) t += a;
    }
    return t;
  }

  @override
  Map<String, Object?> toJson() => {'kind': 'arrows', 'arrows': arrows};
}

/// Ввод итогом подхода (input: end_total).
final class TotalValue extends ScoreValue {
  @override
  final int total;
  const TotalValue(this.total);

  @override
  Map<String, Object?> toJson() => {'kind': 'total', 'total': total};
}

ScoreValue parseValue(Map<String, Object?> j) => j['kind'] == 'arrows'
    ? ArrowsValue((j['arrows'] as List).cast<int?>())
    : TotalValue(j['total'] as int);

bool sameValue(ScoreValue a, ScoreValue b) {
  if (a is ArrowsValue && b is ArrowsValue) {
    if (a.arrows.length != b.arrows.length) return false;
    for (var i = 0; i < a.arrows.length; i++) {
      if (a.arrows[i] != b.arrows[i]) return false;
    }
    return true;
  }
  return a.total == b.total;
}

/// Полон ли подход из [arrows] стрел.
bool isComplete(ScoreValue v, int arrows) => switch (v) {
      ArrowsValue(arrows: final a) => a.length == arrows && !a.contains(null),
      TotalValue() => true,
    };

/// null — значение допустимо; иначе код причины (флаг invalid_value).
String? checkValue(ScoreValue v, {required int arrows, required List<int> allowed}) {
  switch (v) {
    case ArrowsValue(arrows: final a):
      if (a.length > arrows) return 'too_many_arrows';
      for (final x in a) {
        if (x != null && !allowed.contains(x)) return 'arrow_value_not_allowed';
      }
    case TotalValue(total: final t):
      if (t > arrows * allowed.last) return 'total_out_of_range';
  }
  return null;
}
```

`packages/core/lib/src/scoring/subject.dart`:
```dart
/// Субъект значения: подход квалификации, раунд дуэли одной стороны,
/// фаза перестрелки одной стороны. `key` — ключ в книге.
sealed class SubjectKey {
  const SubjectKey();
  String get key;
}

final class EndSubject extends SubjectKey {
  final String entryId;
  final int end;
  const EndSubject(this.entryId, this.end);
  @override
  String get key => 'end:$entryId:$end';
}

final class RoundSubject extends SubjectKey {
  final String matchId;
  final int round;
  final int side;
  final String entryId;
  const RoundSubject(this.matchId, this.round, this.side, this.entryId);

  /// entryId не входит в ключ: слот стороны один, а кто в нём стрелял —
  /// отдельная проверка (bracket_conflict, Task 11).
  @override
  String get key => 'round:$matchId:$round:$side';
}

final class ShootoffSubject extends SubjectKey {
  final String matchId;
  final int side;
  final String entryId;
  final int phase;
  const ShootoffSubject(this.matchId, this.side, this.entryId, this.phase);
  @override
  String get key => 'so:$matchId:$side:$phase';
}

SubjectKey parseSubject(Map<String, Object?> j) => switch (j['subject']) {
      'end' => EndSubject(j['entry_id'] as String, j['end'] as int),
      'round' => RoundSubject(j['match_id'] as String, j['round'] as int,
          j['side'] as int, j['entry_id'] as String),
      _ => ShootoffSubject(j['match_id'] as String, j['side'] as int,
          j['entry_id'] as String, j['phase'] as int),
    };

String? subjectEntryId(SubjectKey s) => switch (s) {
      EndSubject(:final entryId) => entryId,
      RoundSubject(:final entryId) => entryId,
      ShootoffSubject(:final entryId) => entryId,
    };
```

`packages/core/lib/src/scoring/ledger.dart`:
```dart
import '../events/event.dart';
import 'score_value.dart';
import 'subject.dart';

typedef ValueValidator = String? Function(SubjectKey subject, ScoreValue value);

final class Candidate {
  final String eventId;
  final String author;
  final ScoreValue value;
  final String? entryId;
  final String? invalidReason;
  const Candidate({
    required this.eventId,
    required this.author,
    required this.value,
    required this.entryId,
    required this.invalidReason,
  });
}

final class SubjectEntry {
  SubjectEntry(this.subject);

  final SubjectKey subject;
  final List<Candidate> candidates = [];

  /// eventId события score.submitted → автор.
  final Map<String, String> _submits = {};

  bool get submitted => _submits.isNotEmpty;
  bool get invalid => candidates.any((c) => c.invalidReason != null);

  List<Candidate> get _valid => [
        for (final c in candidates)
          if (c.invalidReason == null) c,
      ];

  bool get conflict {
    final v = _valid;
    for (var i = 1; i < v.length; i++) {
      if (!sameValue(v[0].value, v[i].value)) return true;
    }
    return false;
  }

  /// Действующее значение: null, если значений нет, есть конфликт или
  /// все значения негодные.
  ScoreValue? get value {
    final v = _valid;
    if (v.isEmpty || conflict) return null;
    return v.first.value;
  }

  Set<String> get entryIds => {
        for (final c in candidates)
          if (c.entryId != null) c.entryId!,
      };
}

/// Книга значений по субъектам (§2.6). Чистая, пополняется событиями
/// строго в порядке orderEvents.
final class SubjectLedger {
  SubjectLedger(this._validator);

  final ValueValidator _validator;
  final Map<String, SubjectEntry> _subjects = {};

  /// eventId → ключ субъекта (для supersedes).
  final Map<String, String> _eventSubject = {};
  final List<String> orphanEventIds = [];

  SubjectEntry? operator [](String key) => _subjects[key];
  List<SubjectEntry> get subjects => List.unmodifiable(_subjects.values);

  SubjectEntry _entry(SubjectKey s) => _subjects.putIfAbsent(s.key, () => SubjectEntry(s));

  Candidate _candidate(Event e, SubjectKey s, ScoreValue v, String? entryId) => Candidate(
        eventId: e.eventId,
        author: e.effectiveAuthor,
        value: v,
        entryId: entryId,
        invalidReason: _validator(s, v),
      );

  void apply(Event e) {
    switch (e.type) {
      case 'score.entered':
        final s = parseSubject(e.payload['subject']! as Map<String, Object?>);
        final v = parseValue(e.payload['value']! as Map<String, Object?>);
        final entry = _entry(s);
        entry.candidates.removeWhere((c) => c.author == e.effectiveAuthor);
        entry.candidates.add(_candidate(e, s, v, subjectEntryId(s)));
        _eventSubject[e.eventId] = s.key;
      case 'score.submitted':
        final s = parseSubject(e.payload['subject']! as Map<String, Object?>);
        _entry(s)._submits[e.eventId] = e.effectiveAuthor;
        _eventSubject[e.eventId] = s.key;
      case 'score.corrected':
        final entry = _target(e);
        if (entry == null) return;
        final v = parseValue(e.payload['value']! as Map<String, Object?>);
        final target = entry.candidates.where((c) => c.eventId == e.supersedesEventId);
        final entryId = target.isNotEmpty ? target.first.entryId : subjectEntryId(entry.subject);
        entry.candidates
          ..clear()
          ..add(_candidate(e, entry.subject, v, entryId));
        _eventSubject[e.eventId] = entry.subject.key;
      case 'score.voided':
        final entry = _target(e);
        if (entry == null) return;
        entry.candidates.removeWhere((c) => c.eventId == e.supersedesEventId);
        entry._submits.remove(e.supersedesEventId);
    }
  }

  SubjectEntry? _target(Event e) {
    final key = _eventSubject[e.supersedesEventId];
    if (key == null) {
      orphanEventIds.add(e.eventId);
      return null;
    }
    return _subjects[key];
  }
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/scoring/event_order.dart';
export 'src/scoring/score_value.dart';
export 'src/scoring/subject.dart';
export 'src/scoring/ledger.dart';
export 'src/stage/flags.dart';
export 'src/stage/entry_status.dart';
```

- [ ] **Step 6: Прогнать тесты**

Run: `dart test -p vm,chrome test/scoring`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git add packages/core
git commit -m "feat(core): event ordering, score values and subject ledger"
```

---

### Task 8: Свёртка квалификации — итоги, группы равных, tie.resolved, статусы, посев

**Files:**
- Create: `packages/core/lib/src/stage/qualification.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/stage/qualification_test.dart`

**Interfaces:**
- Consumes: `QualificationParams`, `TiebreakElement` (Task 5); `orderEvents`, `SubjectLedger`, `checkValue`, `EndSubject`, `ArrowsValue` (Task 7); `StageFlag`, `FlagCode`, `EntryStatus` (Task 7); `stableSorted`, `compareIntLists`, `checkedInt` (Task 1).
- Produces:
  - `final class QualificationSnapshot {String stageId; QualificationParams params; List<String> entryIds; int? advanceCount; String dsqEffect}` — `entryIds` в порядке снимка `stage.started`; `advanceCount` — размер сетки, `null`, если сетки нет; `dsqEffect` берётся из параметров сетки дисциплины, а без сетки равен `annul_all` (значение по умолчанию).
  - `final class StandingRow {String entryId; EntryStatus status; int? position; int total; List<int> tiebreak; List<int?> ends; String? tieGroupKey; bool qualified; Map<String, Object?> toJson()}`.
  - `final class TieGroup {String key; List<String> members; int startPosition; bool needsResolution; String state; Map<String, Object?> toJson()}` — `state`: `resolved | unresolved | stale | contradicted | not_needed`.
  - `final class QualificationState {List<StandingRow> standings; List<TieGroup> tieGroups; List<StageFlag> flags; List<String>? seeds; SubjectLedger ledger; Map<String, Object?> toJson()}`.
  - `QualificationState foldQualification(QualificationSnapshot snap, Iterable<Event> events)`.
  - `ValueValidator qualificationValueValidator(QualificationParams p, Set<String> entryIds)`.

Правила (§4.3, Review Focus 1):
- **Статусы учитывают момент:**

  | Статус | В таблице квалификации | В отборе и посеве |
  |---|---|---|
  | `active` | ранжируется | да |
  | `dns` (не вышел на первый подход) | без позиции, после ранжированных | нет |
  | `withdrawn` (снялся после квалификации) | **ранжируется со своим итогом** | нет, вместо него проходит следующий |
  | `dsq` при `annul_all` | без позиции, после ранжированных | нет |
  | `dsq` при `forfeit_remaining` | ранжируется со своим итогом | нет |

  «Проходит следующий» значит, что граница отбора и номера посева считаются **только по допущенным** (`active`) заявкам.
- **Вектор тай-брейка** строится по цепочке до первого маркера (`shootoff` / `tie`).
- **Ключ группы равных** — `tb:<вектор через запятую>`.
- **Группа требует разрешения**, если в ней ≥2 **допущенные** заявки, есть `advanceCount` и начальная позиция группы среди допущенных ≤ `advanceCount`. Это покрывает и границу отбора, и равенства внутри топ-N. Состав группы для `tie.resolved` — полный, вместе со снявшимися: так её видит таблица.
- **Счёт перестрелки в `tie.resolved`.** Поле `shootoff_scores` допустимо только при `method: shootoff`, иначе — флаг `invalid_value` с `ref = eventId`. Если оно есть:
  - его участники должны совпадать с `members`, иначе `invalid_value`;
  - ядро не пересчитывает счёт, но проверяет, что в `order` никто не стоит выше участника с бо́льшим счётом. Иначе флаг `tie_order_contradicts_score` с `ref = group_key`, и решение не применяется.
  - Равный счёт допускает любой порядок: его решает следующая фаза (центр, замер).
- **Решение `tie.resolved` применяется**, только если его `members` совпадает с составом группы. Иначе:
  - группа требует разрешения → флаг `tie_resolution_stale`;
  - иначе игнорируется.
- **Без решения** группа, требующая разрешения, даёт флаг `tie_unresolved`, и её участники делят начальную позицию.
- **Кто проходит (`qualified`)** — только допущенные:
  - место среди допущенных ≤ N;
  - у неразрешённой группы, пересекающей границу, у всех `qualified = false`;
  - неразрешённая группа целиком внутри топ-N проходит.
- **`seeds`** — первые `min(N, допущенных)` допущенных заявок итогового порядка, только если блокирующих флагов нет. Иначе `null`.
- **Некорректные ссылки** — `order` не перестановка `members`, статус неизвестной заявки — дают флаг `invalid_value` с `ref = eventId`.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/stage/qualification_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const params = QualificationParams(
  ends: 2,
  arrowsPerEnd: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

QualificationState fold(
  List<String> entries,
  List<Event> events, {
  int? advance = 2,
  String dsqEffect = 'annul_all',
}) =>
    foldQualification(
      QualificationSnapshot(
        stageId: 'stage-1',
        params: params,
        entryIds: entries,
        advanceCount: advance,
        dsqEffect: dsqEffect,
      ),
      events,
    );

/// Каждой заявке — два подхода с заданными стрелами.
List<Event> scores(EventBuilder b, Map<String, List<List<int?>>> byEntry) => [
      for (final e in byEntry.entries)
        for (var i = 0; i < e.value.length; i++) ...b.end(e.key, i + 1, e.value[i]),
    ];

List<String> codes(QualificationState s) => [for (final f in s.flags) '${f.code}:${f.ref}'];

void main() {
  test('ranks by total; seeds when nothing blocks', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c'], scores(b, {
      'a': [[1, 0, 0], [0, 0, 0]], // 1
      'b': [[1, 1, 1], [1, 1, 0]], // 5
      'c': [[1, 1, 0], [0, 0, 1]], // 3
    }));
    expect(s.standings.map((r) => [r.entryId, r.position, r.total, r.qualified]), [
      ['b', 1, 5, true],
      ['c', 2, 3, true],
      ['a', 3, 1, false],
    ]);
    expect(s.standings.first.ends, [3, 2]);
    expect(s.flags, isEmpty);
    expect(s.seeds, ['b', 'c']);
  });

  test('tie across the cut is unresolved until tie.resolved', () {
    final b = EventBuilder();
    final base = scores(b, {
      'a': [[1, 1, 1], [1, 1, 1]], // 6
      'b': [[1, 1, 0], [0, 0, 0]], // 2
      'c': [[1, 0, 1], [0, 0, 0]], // 2
    });
    final open = fold(['a', 'b', 'c'], base);
    expect(codes(open), ['tie_unresolved:tb:2']);
    expect(open.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['b', 2, false],
      ['c', 2, false],
    ]);
    expect(open.seeds, isNull);
    expect(open.tieGroups.single.state, 'unresolved');

    final closed = fold(['a', 'b', 'c'], [
      ...base,
      b.tieResolved([tieGroup('tb:2', ['b', 'c'], ['c', 'b'])]),
    ]);
    expect(closed.flags, isEmpty);
    expect(closed.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['c', 2, true],
      ['b', 3, false],
    ]);
    expect(closed.seeds, ['a', 'c']);
  });

  test('tie inside top-N qualifies but blocks seeding', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c'], scores(b, {
      'a': [[1, 1, 1], [0, 0, 0]], // 3
      'b': [[1, 1, 1], [0, 0, 0]], // 3
      'c': [[0, 0, 0], [0, 0, 0]], // 0
    }));
    expect(codes(s), ['tie_unresolved:tb:3']);
    expect(s.standings.where((r) => r.qualified).map((r) => r.entryId), ['a', 'b']);
    expect(s.seeds, isNull);
  });

  test('tie below the cut shares a position and does not block', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c'], scores(b, {
      'a': [[1, 1, 1], [0, 0, 0]],
      'b': [[0, 0, 0], [0, 0, 0]],
      'c': [[0, 0, 0], [0, 0, 0]],
    }), advance: 1);
    expect(s.flags, isEmpty);
    expect(s.standings.map((r) => r.position), [1, 2, 2]);
    expect(s.tieGroups.single.state, 'not_needed');
    expect(s.seeds, ['a']);
  });

  test('resolution goes stale when the group composition changes', () {
    final b = EventBuilder();
    final cEnd = b.endArrows('c', 2, [1, 0, 0]);
    final events = [
      ...scores(b, {
        'a': [[1, 1, 0], [0, 0, 0]], // 2
        'b': [[1, 0, 0], [1, 0, 0]], // 2
      }),
      ...b.end('c', 1, [1, 0, 0]),
      cEnd, // c = 2
      b.tieResolved([tieGroup('tb:2', ['a', 'b', 'c'], ['c', 'b', 'a'])]),
      b.correct(cEnd, arrows([0, 0, 0])), // c = 1 → группа tb:2 = {a, b}
    ];
    final s = fold(['a', 'b', 'c'], events);
    expect(codes(s), ['tie_resolution_stale:tb:2']);
    expect(s.seeds, isNull);
  });

  test('countback in the chain separates equal totals', () {
    const withCountback = QualificationParams(
      ends: 2,
      arrowsPerEnd: 3,
      arrowValues: [0, 1],
      input: 'per_arrow',
      entryMode: 'single',
      tiebreak: [TotalTb(), CountEndValueTb(3)],
    );
    final b = EventBuilder();
    final s = foldQualification(
      const QualificationSnapshot(
        stageId: 'stage-1',
        params: withCountback,
        entryIds: ['a', 'b'],
        advanceCount: 1,
      ),
      scores(b, {
        'a': [[1, 1, 0], [1, 0, 0]], // 3, ни одного подхода на 3
        'b': [[1, 1, 1], [0, 0, 0]], // 3, один подход на 3
      }),
    );
    expect(s.standings.map((r) => r.entryId), ['b', 'a']);
    expect(s.flags, isEmpty);
  });

  test('dns and dsq under annul_all are listed after ranked entries without a position', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c'], [
      ...scores(b, {
        'a': [[1, 1, 1], [1, 1, 1]],
        'b': [[1, 0, 0], [0, 0, 0]],
      }),
      b.statusChanged('c', 'dns'),
      b.statusChanged('a', 'dsq'),
    ]);
    expect(s.standings.map((r) => [r.entryId, r.position, r.status.name]), [
      ['b', 1, 'active'],
      ['a', null, 'dsq'],
      ['c', null, 'dns'],
    ]);
    expect(s.seeds, ['b']);
  });

  /// a=6, b=4, c=2, d=1; в сетку 2.
  List<Event> fourEntries(EventBuilder b) => scores(b, {
        'a': [[1, 1, 1], [1, 1, 1]],
        'b': [[1, 1, 1], [1, 0, 0]],
        'c': [[1, 1, 0], [0, 0, 0]],
        'd': [[1, 0, 0], [0, 0, 0]],
      });

  test('withdrawn keeps its place in the table but the next entry advances', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [...fourEntries(b), b.statusChanged('b', 'withdrawn')]);
    expect(s.standings.map((r) => [r.entryId, r.position, r.total, r.qualified]), [
      ['a', 1, 6, true],
      ['b', 2, 4, false],
      ['c', 3, 2, true],
      ['d', 4, 1, false],
    ]);
    expect(s.seeds, ['a', 'c']);
  });

  test('dsq under forfeit_remaining keeps its total but does not advance', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [...fourEntries(b), b.statusChanged('b', 'dsq')],
        dsqEffect: 'forfeit_remaining');
    expect(s.standings.map((r) => [r.entryId, r.position, r.qualified]), [
      ['a', 1, true],
      ['b', 2, false],
      ['c', 3, true],
      ['d', 4, false],
    ]);
    expect(s.seeds, ['a', 'c']);
  });

  test('a tie with only one eligible member needs no resolution', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c'], [
      ...scores(b, {
        'a': [[1, 1, 1], [1, 1, 1]], // 6
        'b': [[1, 1, 1], [0, 0, 0]], // 3
        'c': [[1, 1, 1], [0, 0, 0]], // 3
      }),
      b.statusChanged('b', 'withdrawn'),
    ]);
    expect(s.flags, isEmpty);
    expect(s.tieGroups.single.needsResolution, isFalse);
    expect(s.seeds, ['a', 'c']);
  });

  group('shootoff scores in tie.resolved', () {
    /// a=6, b=2, c=2, в сетку 2 → группа tb:2 на границе.
    List<Event> boundary(EventBuilder b) => scores(b, {
          'a': [[1, 1, 1], [1, 1, 1]],
          'b': [[1, 1, 0], [0, 0, 0]],
          'c': [[1, 0, 1], [0, 0, 0]],
        });

    Map<String, Object?> resolvedGroup(List<String> order, Map<String, int> totals,
            {String method = 'shootoff'}) =>
        {
          ...tieGroup('tb:2', ['b', 'c'], order, method: method),
          'shootoff_scores': [
            for (final t in totals.entries) {'entry_id': t.key, 'total': t.value},
          ],
        };

    test('order consistent with the score is applied', () {
      final b = EventBuilder();
      final s = fold(['a', 'b', 'c'],
          [...boundary(b), b.tieResolved([resolvedGroup(['c', 'b'], {'b': 5, 'c': 7})])]);
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'c']);
    });

    test('equal score allows either order (decided by a later phase)', () {
      final b = EventBuilder();
      final s = fold(['a', 'b', 'c'],
          [...boundary(b), b.tieResolved([resolvedGroup(['b', 'c'], {'b': 5, 'c': 5})])]);
      expect(s.flags, isEmpty);
      expect(s.seeds, ['a', 'b']);
    });

    test('order contradicting the score is flagged and not applied', () {
      final b = EventBuilder();
      final s = fold(['a', 'b', 'c'],
          [...boundary(b), b.tieResolved([resolvedGroup(['b', 'c'], {'b': 5, 'c': 7})])]);
      expect(codes(s), ['tie_order_contradicts_score:tb:2']);
      expect(s.seeds, isNull);
      expect(s.tieGroups.single.state, 'contradicted');
    });

    test('scores with a non-shootoff method or wrong people are invalid', () {
      final b = EventBuilder();
      final wrongMethod = b.tieResolved([resolvedGroup(['c', 'b'], {'b': 5, 'c': 7}, method: 'protocol')]);
      final s1 = fold(['a', 'b', 'c'], [...boundary(b), wrongMethod]);
      expect(codes(s1), ['invalid_value:${wrongMethod.eventId}', 'tie_unresolved:tb:2']);

      final b2 = EventBuilder();
      final wrongPeople = b2.tieResolved([resolvedGroup(['c', 'b'], {'b': 5, 'a': 7})]);
      final s2 = fold(['a', 'b', 'c'], [...boundary(b2), wrongPeople]);
      expect(codes(s2), ['invalid_value:${wrongPeople.eventId}', 'tie_unresolved:tb:2']);
    });
  });

  test('conflicts, invalid values and bad references become flags, not crashes', () {
    final b = EventBuilder();
    final s = fold(['a', 'b'], [
      b.endArrows('a', 1, [1, 1, 1]),
      b.endArrows('a', 1, [1, 1, 0], author: 'judge-2'),
      b.endArrows('b', 1, [2, 0, 0]),
      b.endArrows('ghost', 1, [1, 0, 0]),
      b.statusChanged('ghost', 'dns'),
    ]);
    expect(codes(s), [
      'invalid_value:end:b:1',
      'invalid_value:end:ghost:1',
      'invalid_value:ev-00005', // statusChanged('ghost') — пятое событие
      'score_conflict:end:a:1',
    ]);
    expect(s.seeds, isNull);
  });

  test('without a following bracket, ties never block', () {
    final b = EventBuilder();
    final s = fold(['a', 'b'], scores(b, {
      'a': [[1, 0, 0], [0, 0, 0]],
      'b': [[1, 0, 0], [0, 0, 0]],
    }), advance: null);
    expect(s.flags, isEmpty);
    expect(s.seeds, isNull);
    expect(s.standings.map((r) => r.qualified), [false, false]);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/stage/qualification_test.dart`
Expected: FAIL — `foldQualification` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/stage/qualification.dart`:
```dart
import '../events/event.dart';
import '../formats/qualification_params.dart';
import '../scoring/event_order.dart';
import '../scoring/ledger.dart';
import '../scoring/score_value.dart';
import '../scoring/subject.dart';
import '../util/safe_int.dart';
import '../util/stable_sort.dart';
import 'entry_status.dart';
import 'flags.dart';

final class QualificationSnapshot {
  final String stageId;
  final QualificationParams params;
  final List<String> entryIds;
  final int? advanceCount;

  /// forfeit_remaining | annul_all — из параметров сетки дисциплины.
  final String dsqEffect;
  const QualificationSnapshot({
    required this.stageId,
    required this.params,
    required this.entryIds,
    required this.advanceCount,
    this.dsqEffect = 'annul_all',
  });
}

final class StandingRow {
  final String entryId;
  final EntryStatus status;
  final int? position;
  final int total;
  final List<int> tiebreak;
  final List<int?> ends;
  final String? tieGroupKey;
  final bool qualified;
  const StandingRow({
    required this.entryId,
    required this.status,
    required this.position,
    required this.total,
    required this.tiebreak,
    required this.ends,
    required this.tieGroupKey,
    required this.qualified,
  });

  Map<String, Object?> toJson() => {
        'entry_id': entryId,
        'status': status.name,
        'position': position,
        'total': total,
        'tiebreak': tiebreak,
        'ends': ends,
        'tie_group_key': tieGroupKey,
        'qualified': qualified,
      };
}

final class TieGroup {
  final String key;
  final List<String> members;
  final int startPosition;
  final bool needsResolution;

  /// resolved | unresolved | stale | contradicted | not_needed
  final String state;
  const TieGroup({
    required this.key,
    required this.members,
    required this.startPosition,
    required this.needsResolution,
    required this.state,
  });

  Map<String, Object?> toJson() => {
        'key': key,
        'members': members,
        'start_position': startPosition,
        'needs_resolution': needsResolution,
        'state': state,
      };
}

final class QualificationState {
  final List<StandingRow> standings;
  final List<TieGroup> tieGroups;
  final List<StageFlag> flags;
  final List<String>? seeds;
  final SubjectLedger ledger;
  const QualificationState({
    required this.standings,
    required this.tieGroups,
    required this.flags,
    required this.seeds,
    required this.ledger,
  });

  Map<String, Object?> toJson() => {
        'standings': [for (final r in standings) r.toJson()],
        'tie_groups': [for (final g in tieGroups) g.toJson()],
        'flags': [for (final f in flags) f.toJson()],
        'seeds': seeds,
      };
}

bool _samePeople(List<String> a, List<String> b) {
  final sa = a.toSet();
  final sb = b.toSet();
  return a.length == sa.length &&
      b.length == sb.length &&
      sa.length == sb.length &&
      sa.containsAll(sb);
}

List<int> _tiebreak(List<ScoreValue?> ends, List<TiebreakElement> chain) {
  final out = <int>[];
  for (final t in chain) {
    switch (t) {
      case TotalTb():
        var sum = 0;
        for (final v in ends) {
          if (v != null) sum += v.total;
        }
        out.add(checkedInt(sum));
      case CountEndValueTb(:final value):
        out.add(ends.where((v) => v != null && v.total == value).length);
      case CountArrowValueTb(:final value):
        var n = 0;
        for (final v in ends) {
          if (v is ArrowsValue) n += v.arrows.where((a) => a == value).length;
        }
        out.add(n);
      case MarkerTb():
        // Дальше равенство разрешает только tie.resolved (§4.3).
        return out;
    }
  }
  return out;
}

/// Проверка значения подхода квалификации — общая для свёртки и для
/// предварительной проверки на клиенте (validateEvent, Task 14).
ValueValidator qualificationValueValidator(QualificationParams p, Set<String> entryIds) =>
    (s, v) {
      if (s is! EndSubject || !entryIds.contains(s.entryId) || s.end > p.ends) {
        return 'unknown_subject';
      }
      return checkValue(v, arrows: p.arrowsPerEnd, allowed: p.arrowValues);
    };

QualificationState foldQualification(
  QualificationSnapshot snap,
  Iterable<Event> events,
) {
  final p = snap.params;
  final ledger = SubjectLedger(qualificationValueValidator(p, snap.entryIds.toSet()));
  final status = {for (final id in snap.entryIds) id: EntryStatus.active};
  final resolutions = <String, _Resolution>{}; // group_key → решение
  final flags = <StageFlag>[];

  for (final e in orderEvents(events.where((e) => e.stageId == snap.stageId))) {
    switch (e.type) {
      case 'score.entered' || 'score.submitted' || 'score.corrected' || 'score.voided':
        ledger.apply(e);
      case 'entry.status_changed':
        final id = e.payload['entry_id']! as String;
        if (status.containsKey(id)) {
          status[id] = EntryStatus.parse(e.payload['status']! as String);
        } else {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        }
      case 'tie.resolved':
        for (final g in (e.payload['groups']! as List).cast<Map<String, Object?>>()) {
          final members = (g['members']! as List).cast<String>();
          final order = (g['order']! as List).cast<String>();
          final scoresJson = (g['shootoff_scores'] as List?)?.cast<Map<String, Object?>>();
          final badScores = scoresJson != null &&
              (g['method'] != 'shootoff' ||
                  !_samePeople(members, [for (final s in scoresJson) s['entry_id']! as String]));
          if (!_samePeople(members, order) || badScores) {
            flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
            continue;
          }
          resolutions[g['group_key']! as String] = _Resolution(
            members,
            order,
            scoresJson == null
                ? null
                : {for (final s in scoresJson) s['entry_id']! as String: s['total']! as int},
          );
        }
    }
  }

  for (final s in ledger.subjects) {
    if (s.conflict) flags.add(StageFlag(FlagCode.scoreConflict, s.subject.key));
    if (s.invalid) flags.add(StageFlag(FlagCode.invalidValue, s.subject.key));
  }
  for (final id in ledger.orphanEventIds) {
    flags.add(StageFlag(FlagCode.invalidValue, id));
  }

  final endValues = <String, List<ScoreValue?>>{};
  final vectors = <String, List<int>>{};
  for (final id in snap.entryIds) {
    final ends = [
      for (var n = 1; n <= p.ends; n++) ledger['end:$id:$n']?.value,
    ];
    endValues[id] = ends;
    vectors[id] = _tiebreak(ends, p.tiebreak);
  }

  // Кто стоит в таблице и кто допущен к отбору (таблица статусов выше).
  bool isRanked(String id) => switch (status[id]!) {
        EntryStatus.active || EntryStatus.withdrawn => true,
        EntryStatus.dns => false,
        EntryStatus.dsq => snap.dsqEffect == 'forfeit_remaining',
      };
  bool eligible(String id) => status[id] == EntryStatus.active;

  final ranked = stableSorted(
    snap.entryIds.where(isRanked),
    (a, b) => compareIntLists(vectors[b]!, vectors[a]!),
  );

  final n = snap.advanceCount;
  final order = <String>[];
  final position = <String, int>{};
  final groupOf = <String, TieGroup>{};
  final eligibleStartOf = <String, int>{};
  final eligibleCountOf = <String, int>{};
  final tieGroups = <TieGroup>[];
  var eligibleBefore = 0;
  var i = 0;
  while (i < ranked.length) {
    var j = i + 1;
    while (j < ranked.length && compareIntLists(vectors[ranked[i]]!, vectors[ranked[j]]!) == 0) {
      j++;
    }
    final members = ranked.sublist(i, j);
    final start = i + 1;
    final eligibleCount = members.where(eligible).length;
    final eligibleStart = eligibleBefore + 1;
    if (members.length == 1) {
      order.add(members.single);
      position[members.single] = start;
    } else {
      final key = 'tb:${vectors[members.first]!.join(',')}';
      final needs = n != null && eligibleCount >= 2 && eligibleStart <= n;
      final res = resolutions[key];
      final String state;
      if (res != null && _samePeople(res.members, members) && res.consistentWithScores) {
        state = 'resolved';
        for (var k = 0; k < res.order.length; k++) {
          order.add(res.order[k]);
          position[res.order[k]] = start + k;
        }
      } else {
        if (res == null) {
          state = needs ? 'unresolved' : 'not_needed';
        } else if (!_samePeople(res.members, members)) {
          state = 'stale';
        } else {
          state = 'contradicted';
        }
        for (final m in members) {
          order.add(m);
          position[m] = start;
        }
        if (state == 'contradicted') {
          // Запись противоречит сама себе — флаг независимо от отбора.
          flags.add(StageFlag(FlagCode.tieOrderContradictsScore, key));
        } else if (needs) {
          flags.add(StageFlag(
            state == 'stale' ? FlagCode.tieResolutionStale : FlagCode.tieUnresolved,
            key,
          ));
        }
      }
      final group = TieGroup(
        key: key,
        members: members,
        startPosition: start,
        needsResolution: needs,
        state: state,
      );
      tieGroups.add(group);
      eligibleStartOf[key] = eligibleStart;
      eligibleCountOf[key] = eligibleCount;
      for (final m in members) {
        groupOf[m] = group;
      }
    }
    eligibleBefore += eligibleCount;
    i = j;
  }

  // Граница отбора и посев — только по допущенным: снявшегося заменяет следующий.
  final eligibleOrder = [
    for (final id in order)
      if (eligible(id)) id,
  ];
  final eligibleRank = {
    for (var k = 0; k < eligibleOrder.length; k++) eligibleOrder[k]: k + 1,
  };

  bool qualified(String id) {
    if (n == null || !eligible(id)) return false;
    final g = groupOf[id];
    if (g != null && g.state != 'resolved' && g.needsResolution) {
      return eligibleStartOf[g.key]! + eligibleCountOf[g.key]! - 1 <= n;
    }
    return eligibleRank[id]! <= n;
  }

  StandingRow row(String id, {required bool inTable}) => StandingRow(
        entryId: id,
        status: status[id]!,
        position: inTable ? position[id] : null,
        total: vectors[id]!.isEmpty ? 0 : vectors[id]!.first,
        tiebreak: vectors[id]!,
        ends: [for (final v in endValues[id]!) v?.total],
        tieGroupKey: inTable ? groupOf[id]?.key : null,
        qualified: inTable && qualified(id),
      );

  final standings = [
    for (final id in order) row(id, inTable: true),
    for (final id in snap.entryIds)
      if (!isRanked(id)) row(id, inTable: false),
  ];
  final allFlags = sortedFlags(flags);
  return QualificationState(
    standings: standings,
    tieGroups: tieGroups,
    flags: allFlags,
    seeds: n != null && allFlags.isEmpty ? eligibleOrder.take(n).toList() : null,
    ledger: ledger,
  );
}

final class _Resolution {
  final List<String> members;
  final List<String> order;

  /// entry_id → счёт перестрелки из shootoff_scores; null — счёт не записан.
  final Map<String, int>? scores;
  const _Resolution(this.members, this.order, this.scores);

  /// Никто не стоит выше участника с бо́льшим счётом (равный — любой порядок).
  bool get consistentWithScores {
    final s = scores;
    if (s == null) return true;
    for (var k = 1; k < order.length; k++) {
      if (s[order[k]]! > s[order[k - 1]]!) return false;
    }
    return true;
  }
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/stage/qualification.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/stage/qualification_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): qualification fold with tie groups, resolutions and seeding"
```

---

### Task 9: Посев и структура олимпийской сетки

**Files:**
- Create: `packages/core/lib/src/bracket/seeding.dart`, `packages/core/lib/src/bracket/structure.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/bracket/seeding_test.dart`, `packages/core/test/bracket/structure_test.dart`

**Interfaces:**
- Produces:
  - `List<(int, int)> seedPairs(int size)` — пары первого круга по позициям 1..size/2: `(посев стороны 1, посев стороны 2)`. Алгоритм «удвоения»: из `(a, b)` для сетки `m` получаются `(a, m+1-a)` и `(m+1-b, b)`.
  - `final class MatchSlot {int round; int position; bool third; String get key}` (`r<round>:p<position>` или `third`).
  - `sealed class Feed`; `SeedFeed(int seed)`; `WinnerFeed(MatchSlot from)`; `LoserFeed(MatchSlot from)`.
  - `final class BracketStructure {BracketStructure(int size, {required bool thirdPlace}); int size; bool thirdPlace; int get rounds; List<MatchSlot> get slots; Feed feed(MatchSlot slot, int side); (MatchSlot, int)? promotion(MatchSlot slot)}` — `slots` упорядочены по кругу и позиции, `third` — последним.

Эталон — таблицы посева старого приложения (`admin_panel_screen.dart` / `jamby_bracket_screen.dart`), включая стороны. Продвижение: позиция p → позиция ⌈p/2⌉ следующего круга, нечётная p → сторона 1 (как `computePromotion` старого `bracket_progression.dart`).

- [ ] **Step 1: Написать падающие тесты**

`packages/core/test/bracket/seeding_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

List<List<int>> pairs(int size) => [for (final (a, b) in seedPairs(size)) [a, b]];

void main() {
  test('matches the legacy tables for 4, 8, 16, 32 and 64', () {
    expect(pairs(2), [[1, 2]]);
    expect(pairs(4), [[1, 4], [3, 2]]);
    expect(pairs(8), [[1, 8], [5, 4], [3, 6], [7, 2]]);
    expect(pairs(16), [
      [1, 16], [9, 8], [5, 12], [13, 4], [3, 14], [11, 6], [7, 10], [15, 2],
    ]);
    expect(pairs(32), [
      [1, 32], [17, 16], [9, 24], [25, 8], [5, 28], [21, 12], [13, 20], [29, 4],
      [3, 30], [19, 14], [11, 22], [27, 6], [7, 26], [23, 10], [15, 18], [31, 2],
    ]);
    expect(pairs(64), [
      [1, 64], [33, 32], [17, 48], [49, 16], [9, 56], [41, 24], [25, 40], [57, 8],
      [5, 60], [37, 28], [21, 44], [53, 12], [13, 52], [45, 20], [29, 36], [61, 4],
      [3, 62], [35, 30], [19, 46], [51, 14], [11, 54], [43, 22], [27, 38], [59, 6],
      [7, 58], [39, 26], [23, 42], [55, 10], [15, 50], [47, 18], [31, 34], [63, 2],
    ]);
  });

  test('every seed appears exactly once', () {
    for (final size in [2, 4, 8, 16, 32, 64, 128]) {
      final all = [for (final (a, b) in seedPairs(size)) ...[a, b]];
      expect(all.toSet(), {for (var i = 1; i <= size; i++) i}, reason: '$size');
    }
  });
}
```

`packages/core/test/bracket/structure_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  final s32 = BracketStructure(32, thirdPlace: true);

  test('rounds and slot order', () {
    expect(s32.rounds, 5);
    expect(s32.slots.length, 16 + 8 + 4 + 2 + 1 + 1);
    expect(s32.slots.first.key, 'r1:p1');
    expect(s32.slots[s32.slots.length - 2].key, 'r5:p1');
    expect(s32.slots.last.key, 'third');
  });

  test('feeds: seeds in round 1, winners later, semi losers into third', () {
    expect((s32.feed(const MatchSlot(1, 2), 1) as SeedFeed).seed, 17);
    expect((s32.feed(const MatchSlot(1, 2), 2) as SeedFeed).seed, 16);
    final w = s32.feed(const MatchSlot(2, 3), 2) as WinnerFeed;
    expect(w.from.key, 'r1:p6');
    final l1 = s32.feed(MatchSlot.thirdPlace, 1) as LoserFeed;
    final l2 = s32.feed(MatchSlot.thirdPlace, 2) as LoserFeed;
    expect([l1.from.key, l2.from.key], ['r4:p1', 'r4:p2']);
  });

  test('promotion matches the legacy rule (odd position -> side 1)', () {
    final (next1, side1) = s32.promotion(const MatchSlot(1, 5))!;
    expect([next1.key, side1], ['r2:p3', 1]);
    final (next2, side2) = s32.promotion(const MatchSlot(1, 6))!;
    expect([next2.key, side2], ['r2:p3', 2]);
    expect(s32.promotion(const MatchSlot(5, 1)), isNull);
    expect(s32.promotion(MatchSlot.thirdPlace), isNull);
  });

  test('no third place slot when disabled', () {
    expect(BracketStructure(8, thirdPlace: false).slots.map((s) => s.key),
        ['r1:p1', 'r1:p2', 'r1:p3', 'r1:p4', 'r2:p1', 'r2:p2', 'r3:p1']);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падают**

Run: `dart test -p vm test/bracket`
Expected: FAIL — `seedPairs` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/bracket/seeding.dart`:
```dart
/// Пары первого круга олимпийской сетки размера [size] (степень двойки).
/// Алгоритм «удвоения» даёт ровно таблицы старого приложения, включая
/// стороны (тест сверяет 4..64).
List<(int, int)> seedPairs(int size) {
  assert(size >= 2 && (size & (size - 1)) == 0, 'size must be a power of two');
  var pairs = <(int, int)>[(1, 2)];
  var m = 2;
  while (m < size) {
    m *= 2;
    pairs = [
      for (final (a, b) in pairs) ...[(a, m + 1 - a), (m + 1 - b, b)],
    ];
  }
  return pairs;
}
```

`packages/core/lib/src/bracket/structure.dart`:
```dart
import 'seeding.dart';

final class MatchSlot {
  final int round;
  final int position;
  final bool third;
  const MatchSlot(this.round, this.position) : third = false;
  const MatchSlot._third()
      : round = 0,
        position = 1,
        third = true;

  static const MatchSlot thirdPlace = MatchSlot._third();

  String get key => third ? 'third' : 'r$round:p$position';

  static MatchSlot parse(String key) {
    if (key == 'third') return thirdPlace;
    final m = RegExp(r'^r(\d+):p(\d+)$').firstMatch(key)!;
    return MatchSlot(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }
}

sealed class Feed {
  const Feed();
}

final class SeedFeed extends Feed {
  final int seed;
  const SeedFeed(this.seed);
}

final class WinnerFeed extends Feed {
  final MatchSlot from;
  const WinnerFeed(this.from);
}

final class LoserFeed extends Feed {
  final MatchSlot from;
  const LoserFeed(this.from);
}

final class BracketStructure {
  BracketStructure(this.size, {required this.thirdPlace})
      : assert(size >= 2 && (size & (size - 1)) == 0),
        _pairs = seedPairs(size);

  final int size;
  final bool thirdPlace;
  final List<(int, int)> _pairs;

  int get rounds {
    var r = 0;
    for (var n = size; n > 1; n >>= 1) {
      r++;
    }
    return r;
  }

  int matchesInRound(int round) => size >> round;

  List<MatchSlot> get slots => [
        for (var r = 1; r <= rounds; r++)
          for (var p = 1; p <= matchesInRound(r); p++) MatchSlot(r, p),
        if (thirdPlace && rounds >= 2) MatchSlot.thirdPlace,
      ];

  Feed feed(MatchSlot slot, int side) {
    if (slot.third) return LoserFeed(MatchSlot(rounds - 1, side));
    if (slot.round == 1) {
      final (a, b) = _pairs[slot.position - 1];
      return SeedFeed(side == 1 ? a : b);
    }
    return WinnerFeed(MatchSlot(slot.round - 1, 2 * slot.position - 2 + side));
  }

  /// Куда уходит победитель [slot]: матч следующего круга и сторона.
  (MatchSlot, int)? promotion(MatchSlot slot) {
    if (slot.third || slot.round >= rounds) return null;
    return (
      MatchSlot(slot.round + 1, (slot.position + 1) ~/ 2),
      slot.position.isOdd ? 1 : 2,
    );
  }
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/bracket/seeding.dart';
export 'src/bracket/structure.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/bracket`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): algorithmic seeding matching legacy tables, bracket structure"
```

---

### Task 10: Решение матча — раунды, фазы перестрелки, замер, решение судьи, walkover

**Files:**
- Create: `packages/core/lib/src/stage/match_state.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/stage/match_state_test.dart`

**Interfaces:**
- Consumes: `MatchCumulativeParams`, `ArrowsPhase`, `ClosestToCenterPhase` (Task 5); `SubjectLedger`, `ValueValidator`, `checkValue`, `isComplete`, субъекты (Task 7); `StageFlag`, `FlagCode` (Task 7).
- Produces:
  - `ValueValidator matchValueValidator(MatchCumulativeParams p, Set<String> knownMatchIds)`.
  - `final class MatchInputs {String matchId; String? entry1; String? entry2; bool available1; bool available2; bool sidePending; Map<int, int> measuredMm; int? judgedWinnerSide; String? legacyWinnerEntry; bool completed}` — `sidePending`: хотя бы одна сторона ещё ждёт свой матч-источник. Пустота такой стороны временная, поэтому bye и walkover не применяются.
  - `final class MatchResult {String status; int? winnerSide; String method; List<int?> rounds1; List<int?> rounds2; int total1; int total2; List<StageFlag> flags; List<StageFlag> notes; Map<String, Object?> toJson()}`:
    - `status`: `pending | in_progress | decided | void`;
    - `method`: `none | score | shootoff | measured | judged | walkover | bye | double_walkover | legacy`.
  - `MatchResult decideMatch(MatchInputs m, MatchCumulativeParams p, SubjectLedger ledger)`.

Правила:
- **Решение принимается только по отправленным (`submitted`) и полным раундам.** Живые суммы (`rounds1/2`, `total1/2`) включают и неотправленный ввод.
- **Порядок решения:**
  1. `legacy`: заметка `legacy_no_score`; если победитель не из этого матча — флаг `invalid_value`.
  2. Решено по очкам: сумма раундов → фазы перестрелки по порядку → `closest_to_center`: сначала `judged`; при `measure: mm` — меньший замер побеждает, равные замеры ждут `judged`.
  3. Если по очкам не решено, действует доступность сторон:
     - один доступен → `walkover` (или `bye`, если второй слот пуст);
     - оба недоступны → `void` / `double_walkover`.
- **Фазы исчерпаны без решения** (в Жамбы нет решающей фазы) → флаг `shootoff_exhausted` до `shootoff.judged`.
- **Флаги завершения:**
  - `match_completion_missing` — решено методом `score | shootoff | measured | judged`, а `completed == false`;
  - `match_completion_invalid` — `completed == true`, а матч не решён.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/stage/match_state_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const puta = MatchCumulativeParams(
  rounds: 2,
  arrowsPerRound: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  shootoff: [
    ArrowsPhase(arrows: 3, arrowValues: [0, 1]),
    ArrowsPhase(arrows: 1, arrowValues: [0, 1]),
    ClosestToCenterPhase(measure: 'mm'),
  ],
);

const jamby = MatchCumulativeParams(
  rounds: 1,
  arrowsPerRound: 1,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  shootoff: [ArrowsPhase(arrows: 1, arrowValues: [0, 1, 2, 3, 4, 5])],
);

MatchResult decide(
  List<Event> events, {
  MatchCumulativeParams p = puta,
  String? e1 = 'x',
  String? e2 = 'y',
  bool a1 = true,
  bool a2 = true,
  Map<int, int> mm = const {},
  int? judged,
  String? legacy,
  bool completed = false,
}) {
  final ledger = SubjectLedger(matchValueValidator(p, {'m'}));
  for (final e in orderEvents(events)) {
    ledger.apply(e);
  }
  return decideMatch(
    MatchInputs(
      matchId: 'm',
      entry1: e1,
      entry2: e2,
      available1: a1,
      available2: a2,
      measuredMm: mm,
      judgedWinnerSide: judged,
      legacyWinnerEntry: legacy,
      completed: completed,
    ),
    p,
    ledger,
  );
}

List<Event> rounds(EventBuilder b, List<List<int?>> side1, List<List<int?>> side2) => [
      for (var r = 0; r < side1.length; r++) ...b.round('m', r + 1, 1, 'x', side1[r]),
      for (var r = 0; r < side2.length; r++) ...b.round('m', r + 1, 2, 'y', side2[r]),
    ];

List<String> codes(List<StageFlag> f) => [for (final x in f) '${x.code}:${x.ref}'];

void main() {
  test('decided by score once both sides submitted every round', () {
    final b = EventBuilder();
    final r = decide([...rounds(b, [[1, 1, 1], [1, 0, 0]], [[1, 0, 0], [0, 0, 0]])],
        completed: true);
    expect([r.status, r.method, r.winnerSide, r.total1, r.total2], ['decided', 'score', 1, 4, 1]);
    expect(r.flags, isEmpty);
  });

  test('live totals include unsubmitted input but do not decide', () {
    final b = EventBuilder();
    final r = decide([
      ...b.round('m', 1, 1, 'x', [1, 1, 1]),
      b.roundArrows('m', 1, 2, 'y', [0, 0, null]),
    ]);
    expect([r.status, r.total1, r.total2, r.rounds2], ['in_progress', 3, 0, [0, null]]);
    expect(r.winnerSide, isNull);
  });

  test('tie goes through shootoff phases in order', () {
    final b = EventBuilder();
    final base = rounds(b, [[1, 1, 0], [0, 0, 0]], [[0, 1, 1], [0, 0, 0]]);
    final phase1Tie = [
      ...b.shootoff('m', 1, 'x', 1, [1, 0, 0]),
      ...b.shootoff('m', 2, 'y', 1, [0, 0, 1]),
    ];
    final phase2 = [
      ...b.shootoff('m', 1, 'x', 2, [0]),
      ...b.shootoff('m', 2, 'y', 2, [1]),
    ];
    final r = decide([...base, ...phase1Tie, ...phase2], completed: true);
    expect([r.status, r.method, r.winnerSide], ['decided', 'shootoff', 2]);
  });

  test('closest to center: smaller distance wins, equal waits for judge', () {
    final b = EventBuilder();
    final tied = [
      ...rounds(b, [[1, 0, 0], [0, 0, 0]], [[0, 0, 1], [0, 0, 0]]),
      ...b.shootoff('m', 1, 'x', 1, [1, 1, 1]),
      ...b.shootoff('m', 2, 'y', 1, [1, 1, 1]),
      ...b.shootoff('m', 1, 'x', 2, [1]),
      ...b.shootoff('m', 2, 'y', 2, [1]),
    ];
    final measured = decide(tied, mm: {1: 40, 2: 12}, completed: true);
    expect([measured.method, measured.winnerSide], ['measured', 2]);
    final equal = decide(tied, mm: {1: 20, 2: 20});
    expect([equal.status, equal.winnerSide], ['in_progress', null]);
    final judged = decide(tied, mm: {1: 20, 2: 20}, judged: 1, completed: true);
    expect([judged.method, judged.winnerSide], ['judged', 1]);
  });

  test('exhausted phases flag shootoff_exhausted until judged', () {
    final b = EventBuilder();
    final events = [
      ...b.round('m', 1, 1, 'x', [1]),
      ...b.round('m', 1, 2, 'y', [1]),
      ...b.shootoff('m', 1, 'x', 1, [4]),
      ...b.shootoff('m', 2, 'y', 1, [4]),
    ];
    final open = decide(events, p: jamby);
    expect(codes(open.flags), ['shootoff_exhausted:m']);
    final closed = decide(events, p: jamby, judged: 2, completed: true);
    expect([closed.method, closed.winnerSide, closed.flags], ['judged', 2, isEmpty]);
  });

  test('walkover, bye and double walkover', () {
    final b = EventBuilder();
    expect([decide([], a2: false).method, decide([], a2: false).winnerSide], ['walkover', 1]);
    final bye = decide([], e1: null, a1: false); // пустой слот всегда недоступен
    expect([bye.method, bye.winnerSide], ['bye', 2]);
    final dbl = decide([], a1: false, a2: false);
    expect([dbl.status, dbl.method, dbl.winnerSide], ['void', 'double_walkover', null]);
    // Сторона ждёт матч-источник — это не bye.
    final waiting = decideMatch(
      const MatchInputs(
        matchId: 'm',
        entry1: 'x',
        entry2: null,
        available1: true,
        available2: false,
        sidePending: true,
      ),
      puta,
      SubjectLedger(matchValueValidator(puta, {'m'})),
    );
    expect([waiting.status, waiting.winnerSide], ['pending', null]);
    // Уже решённый по очкам матч не превращается в walkover при поздней дисквалификации.
    final played = decide(rounds(b, [[1, 1, 1], [1, 1, 1]], [[0, 0, 0], [0, 0, 0]]),
        a1: false, completed: true);
    expect([played.method, played.winnerSide], ['score', 1]);
  });

  test('legacy result decides with a note; unknown winner is invalid', () {
    final ok = decide([], legacy: 'y');
    expect([ok.status, ok.method, ok.winnerSide], ['decided', 'legacy', 2]);
    expect(codes(ok.notes), ['legacy_no_score:m']);
    expect(ok.flags, isEmpty);
    final bad = decide([], legacy: 'zzz');
    expect(codes(bad.flags), ['invalid_value:m']);
  });

  test('completion flags', () {
    final b = EventBuilder();
    final decided = rounds(b, [[1, 1, 1], [1, 1, 1]], [[0, 0, 0], [0, 0, 0]]);
    expect(codes(decide(decided).flags), ['match_completion_missing:m']);
    expect(codes(decide([], completed: true).flags), ['match_completion_invalid:m']);
    expect(decide([], a2: false).flags, isEmpty, reason: 'walkover needs no completion');
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/stage/match_state_test.dart`
Expected: FAIL — `decideMatch` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/stage/match_state.dart`:
```dart
import '../formats/match_params.dart';
import '../formats/shootoff.dart';
import '../scoring/ledger.dart';
import '../scoring/score_value.dart';
import '../scoring/subject.dart';
import 'flags.dart';

ValueValidator matchValueValidator(MatchCumulativeParams p, Set<String> knownMatchIds) =>
    (s, v) => switch (s) {
          RoundSubject(:final matchId, :final round) =>
            !knownMatchIds.contains(matchId) || round > p.rounds
                ? 'unknown_subject'
                : checkValue(v, arrows: p.arrowsPerRound, allowed: p.arrowValues),
          ShootoffSubject(:final matchId, :final phase) =>
            !knownMatchIds.contains(matchId) || phase > p.shootoff.length
                ? 'unknown_subject'
                : switch (p.shootoff[phase - 1]) {
                    ArrowsPhase(:final arrows, :final arrowValues) =>
                      checkValue(v, arrows: arrows, allowed: arrowValues),
                    ClosestToCenterPhase() => 'not_a_scoring_phase',
                  },
          EndSubject() => 'unknown_subject',
        };

final class MatchInputs {
  final String matchId;
  final String? entry1;
  final String? entry2;

  /// Участник есть в слоте и его статус active.
  final bool available1;
  final bool available2;

  /// Хотя бы одна сторона ждёт матч-источник: её пустота временная,
  /// bye/walkover не применяются.
  final bool sidePending;

  /// Сторона → последний замер в мм (shootoff.measured).
  final Map<int, int> measuredMm;
  final int? judgedWinnerSide;
  final String? legacyWinnerEntry;

  /// Есть действующее событие match.completed.
  final bool completed;

  const MatchInputs({
    required this.matchId,
    required this.entry1,
    required this.entry2,
    required this.available1,
    required this.available2,
    this.sidePending = false,
    this.measuredMm = const {},
    this.judgedWinnerSide,
    this.legacyWinnerEntry,
    this.completed = false,
  });
}

final class MatchResult {
  final String status;
  final int? winnerSide;
  final String method;
  final List<int?> rounds1;
  final List<int?> rounds2;
  final int total1;
  final int total2;
  final List<StageFlag> flags;
  final List<StageFlag> notes;
  const MatchResult({
    required this.status,
    required this.winnerSide,
    required this.method,
    required this.rounds1,
    required this.rounds2,
    required this.total1,
    required this.total2,
    required this.flags,
    required this.notes,
  });

  Map<String, Object?> toJson() => {
        'status': status,
        'winner_side': winnerSide,
        'method': method,
        'rounds1': rounds1,
        'rounds2': rounds2,
        'total1': total1,
        'total2': total2,
        'flags': [for (final f in flags) f.toJson()],
        'notes': [for (final n in notes) n.toJson()],
      };
}

const _needsCompletion = {'score', 'shootoff', 'measured', 'judged'};

MatchResult decideMatch(MatchInputs m, MatchCumulativeParams p, SubjectLedger ledger) {
  final id = m.matchId;
  final flags = <StageFlag>[];
  final notes = <StageFlag>[];

  ScoreValue? live(String key) => ledger[key]?.value;
  ScoreValue? done(String key, int arrows) {
    final s = ledger[key];
    final v = s?.value;
    if (s == null || !s.submitted || v == null || !isComplete(v, arrows)) return null;
    return v;
  }

  final rounds1 = [for (var r = 1; r <= p.rounds; r++) live('round:$id:$r:1')?.total];
  final rounds2 = [for (var r = 1; r <= p.rounds; r++) live('round:$id:$r:2')?.total];
  int sum(List<int?> xs) => xs.fold(0, (a, x) => a + (x ?? 0));
  final total1 = sum(rounds1);
  final total2 = sum(rounds2);
  final touched = ledger.subjects.any((s) => switch (s.subject) {
        RoundSubject(:final matchId) || ShootoffSubject(:final matchId) => matchId == id,
        EndSubject() => false,
      });

  var status = touched ? 'in_progress' : 'pending';
  int? winner;
  var method = 'none';

  void decided(int side, String how) {
    status = 'decided';
    winner = side;
    method = how;
  }

  if (m.legacyWinnerEntry != null) {
    notes.add(StageFlag(FlagCode.legacyNoScore, id));
    final w = m.legacyWinnerEntry;
    if (w == m.entry1) {
      decided(1, 'legacy');
    } else if (w == m.entry2) {
      decided(2, 'legacy');
    } else {
      flags.add(StageFlag(FlagCode.invalidValue, id));
    }
  } else {
    // 1) по очкам
    final allSubmitted = [
      for (var r = 1; r <= p.rounds; r++)
        for (var side = 1; side <= 2; side++) done('round:$id:$r:$side', p.arrowsPerRound),
    ].every((v) => v != null);
    if (allSubmitted && m.entry1 != null && m.entry2 != null) {
      if (total1 != total2) {
        decided(total1 > total2 ? 1 : 2, 'score');
      } else {
        var exhausted = true;
        for (var i = 0; i < p.shootoff.length && status != 'decided'; i++) {
          final phase = p.shootoff[i];
          switch (phase) {
            case ArrowsPhase(:final arrows):
              final s1 = done('so:$id:1:${i + 1}', arrows);
              final s2 = done('so:$id:2:${i + 1}', arrows);
              if (s1 == null || s2 == null) {
                exhausted = false;
                i = p.shootoff.length; // ждём ввода этой фазы
              } else if (s1.total != s2.total) {
                decided(s1.total > s2.total ? 1 : 2, 'shootoff');
              }
            case ClosestToCenterPhase(:final measure):
              exhausted = false;
              if (m.judgedWinnerSide != null) {
                decided(m.judgedWinnerSide!, 'judged');
              } else if (measure == 'mm') {
                final d1 = m.measuredMm[1];
                final d2 = m.measuredMm[2];
                if (d1 != null && d2 != null && d1 != d2) {
                  decided(d1 < d2 ? 1 : 2, 'measured');
                }
              }
          }
        }
        if (status != 'decided' && exhausted) {
          if (m.judgedWinnerSide != null) {
            decided(m.judgedWinnerSide!, 'judged');
          } else {
            flags.add(StageFlag(FlagCode.shootoffExhausted, id));
          }
        }
      }
    }
    // 2) по доступности сторон — только если очки не решили и обе стороны
    //    уже определены (не ждут матч-источник)
    if (status != 'decided' && !m.sidePending) {
      if (m.available1 && !m.available2) {
        decided(1, m.entry2 == null ? 'bye' : 'walkover');
      } else if (!m.available1 && m.available2) {
        decided(2, m.entry1 == null ? 'bye' : 'walkover');
      } else if (!m.available1 && !m.available2) {
        status = 'void';
        method = 'double_walkover';
      }
    }
  }

  if (status == 'decided' && _needsCompletion.contains(method) && !m.completed) {
    flags.add(StageFlag(FlagCode.matchCompletionMissing, id));
  }
  if (m.completed && status != 'decided' && status != 'void') {
    flags.add(StageFlag(FlagCode.matchCompletionInvalid, id));
  }
  // Флаг shootoff_exhausted снимается, когда матч решён судьёй — уже учтено.

  return MatchResult(
    status: status,
    winnerSide: winner,
    method: method,
    rounds1: rounds1,
    rounds2: rounds2,
    total1: total1,
    total2: total2,
    flags: sortedFlags(flags),
    notes: sortedFlags(notes),
  );
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/stage/match_state.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/stage/match_state_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): match decision with shootoff phases, walkover and completion flags"
```

---

### Task 11: Свёртка сетки — слоты, bye/walkover, bracket_conflict, override, перестановка посева

**Files:**
- Create: `packages/core/lib/src/stage/elimination.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/stage/elimination_test.dart`

**Interfaces:**
- Consumes: `BracketParams` (Task 5); `BracketStructure`, `MatchSlot`, `Feed` (Task 9); `decideMatch`, `MatchInputs`, `MatchResult`, `matchValueValidator` (Task 10); `SubjectLedger`, `orderEvents`, субъекты (Task 7); `EntryStatus`, `StageFlag`, `FlagCode`, `sortedFlags` (Task 7).
- Produces:
  - `final class EliminationSnapshot {String stageId; BracketParams params; int size; List<String?> seeds; Map<String, String> matchSlots}`:
    - `seeds[i]` — заявка с посевом i+1; недостающие до `size` считаются `null` (bye);
    - `matchSlots` — `matchId` → ключ слота (`r1:p1` | `third`), берётся из `stage.started.matches`.
  - `final class BracketMatch {String matchId; MatchSlot slot; String? entry1; String? entry2; MatchResult result; String? get winner; String? get loser; Map<String, Object?> toJson()}`.
  - `final class EliminationState {BracketStructure structure; List<BracketMatch> matches; List<StageFlag> flags; List<StageFlag> notes; Map<String, EntryStatus> statuses; SubjectLedger ledger; BracketMatch bySlot(String key); Map<String, Object?> toJson()}`.
  - `EliminationState foldElimination(EliminationSnapshot snap, Iterable<Event> events)`.

**Правило занятости стороны** (§2.6, Review Focus 2). Сначала считается расчётный участник — из посева или победителя/проигравшего матча-источника. Затем:
1. Есть `bracket.override` для этой стороны → участник из override.
2. Иначе, если в матче уже есть очки этой стороны ровно за одну заявку E и E ≠ расчётному → остаётся E («прилипание»).
3. Иначе → расчётный.

Если у стороны есть очки и они не ровно за итогового участника, ставится флаг `bracket_conflict` с `ref = '<matchId>:<side>'`.

**Разрешение конфликта:**
- `bracket.override` на того, за кого уже есть очки;
- либо `score.voided` этих очков — тогда сторона возвращается к расчётному участнику.

**Прочие правила:**
- **Доступность стороны:** участник есть и его статус `active`. Заявка вне этапа недоступна.
- **Временно пустая сторона:** матч-источник ещё не решён (не `decided` и не `void`) и override нет. Тогда в `decideMatch` уходит `sidePending: true`, и соперник **не** проходит по bye.
- **`score.voided`** по `match.completed`, `shootoff.measured` или `shootoff.judged` снимает соответствующее событие. Остальные `score.voided` уходят в книгу.
- **`seed.swapped`** меняет местами посевы a и b.
- **Ссылки на неизвестный матч или заявку, посев вне 1..size** → флаг `invalid_value` с `ref = eventId`.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/stage/elimination_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const params = BracketParams(
  size: FixedBracketSize(4),
  thirdPlace: true,
  dsqEffect: 'annul_all',
  match: MatchCumulativeParams(
    rounds: 1,
    arrowsPerRound: 1,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    shootoff: [ArrowsPhase(arrows: 1, arrowValues: [0, 1])],
  ),
);

const slots = {'m11': 'r1:p1', 'm12': 'r1:p2', 'm21': 'r2:p1', 'm3': 'third'};

EliminationState fold(List<String?> seeds, List<Event> events) => foldElimination(
      EliminationSnapshot(
        stageId: 'stage-1',
        params: params,
        size: 4,
        seeds: seeds,
        matchSlots: slots,
      ),
      events,
    );

/// Один раунд из одной стрелы для каждой стороны + match.completed.
List<Event> play(EventBuilder b, String m, String e1, String e2, int s1, int s2) => [
      ...b.round(m, 1, 1, e1, [s1]),
      ...b.round(m, 1, 2, e2, [s2]),
      b.matchCompleted(m),
    ];

List<Object?> view(EliminationState s) => [
      for (final m in s.matches) [m.slot.key, m.entry1, m.entry2, m.result.method, m.winner],
    ];

List<String> codes(List<StageFlag> f) => [for (final x in f) '${x.code}:${x.ref}'];

void main() {
  test('full bracket with third place', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [
      ...play(b, 'm11', 'a', 'd', 1, 0),
      ...play(b, 'm12', 'c', 'b', 0, 1),
      ...play(b, 'm21', 'a', 'b', 1, 0),
      ...play(b, 'm3', 'd', 'c', 0, 1),
    ]);
    expect(view(s), [
      ['r1:p1', 'a', 'd', 'score', 'a'],
      ['r1:p2', 'c', 'b', 'score', 'b'],
      ['r2:p1', 'a', 'b', 'score', 'a'],
      ['third', 'd', 'c', 'score', 'c'],
    ]);
    expect(s.flags, isEmpty);
    expect(s.bySlot('third').loser, 'd');
  });

  test('missing seed is a bye', () {
    final s = fold(['a', 'b', 'c'], []);
    expect(view(s).first, ['r1:p1', 'a', null, 'bye', 'a']);
    // Финал: a уже есть, вторая сторона ждёт несыгранный r1:p2 — это не bye.
    expect(view(s)[2], ['r2:p1', 'a', null, 'none', null]);
  });

  test('dns before the match is a walkover and cascades into third place', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [
      b.statusChanged('d', 'dns'),
      ...play(b, 'm12', 'c', 'b', 0, 1),
    ]);
    expect(view(s)[0], ['r1:p1', 'a', 'd', 'walkover', 'a']);
    expect(view(s)[3], ['third', 'd', 'c', 'walkover', 'c']);
  });

  test('double absence leaves an empty slot that the next opponent passes as a bye', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [
      b.statusChanged('a', 'dns'),
      b.statusChanged('d', 'withdrawn'),
      ...play(b, 'm12', 'c', 'b', 0, 1),
    ]);
    expect(view(s)[0], ['r1:p1', 'a', 'd', 'double_walkover', null]);
    expect(view(s)[2], ['r2:p1', null, 'b', 'bye', 'b']);
    expect(view(s)[3], ['third', null, 'c', 'bye', 'c']);
  });

  test('correcting a match after the next one started raises bracket_conflict', () {
    final b = EventBuilder();
    final a1 = b.roundArrows('m11', 1, 1, 'a', [1]);
    final d1 = b.roundArrows('m11', 1, 2, 'd', [0]);
    final finalA = b.roundArrows('m21', 1, 1, 'a', [1]);
    final finalASubmit = b.roundSubmit('m21', 1, 1, 'a');
    final finalDone = b.matchCompleted('m21');
    final base = [
      a1, b.roundSubmit('m11', 1, 1, 'a'),
      d1, b.roundSubmit('m11', 1, 2, 'd'),
      b.matchCompleted('m11'),
      ...play(b, 'm12', 'c', 'b', 0, 1),
      finalA, finalASubmit,
      ...b.round('m21', 1, 2, 'b', [0]),
      finalDone,
      b.correct(a1, arrows([0])),
      b.correct(d1, arrows([1])), // теперь m11 выигрывает d
    ];
    final conflicted = fold(['a', 'b', 'c', 'd'], base);
    expect(conflicted.bySlot('r1:p1').winner, 'd');
    expect(conflicted.bySlot('r2:p1').entry1, 'a', reason: 'no silent rewrite');
    expect(codes(conflicted.flags), ['bracket_conflict:m21:1']);

    final keep = fold(['a', 'b', 'c', 'd'], [...base, b.override('m21', 1, 'a')]);
    expect(keep.flags, isEmpty);
    expect(keep.bySlot('r2:p1').entry1, 'a');

    final redo = fold(['a', 'b', 'c', 'd'], [
      ...base,
      b.voidEvent(finalA),
      b.voidEvent(finalASubmit),
      b.voidEvent(finalDone),
    ]);
    expect(redo.flags, isEmpty);
    expect(redo.bySlot('r2:p1').entry1, 'd');
  });

  test('seed swap changes first-round pairs', () {
    final b = EventBuilder();
    final s = fold(['a', 'b', 'c', 'd'], [b.seedSwap(1, 2)]);
    expect(view(s).take(2), [
      ['r1:p1', 'b', 'd', 'none', null],
      ['r1:p2', 'c', 'a', 'none', null],
    ]);
  });

  test('voiding match.completed brings back completion_missing', () {
    final b = EventBuilder();
    final events = play(b, 'm11', 'a', 'd', 1, 0);
    final s = fold(['a', 'b', 'c', 'd'], [...events, b.voidEvent(events.last)]);
    expect(codes(s.flags), ['match_completion_missing:m11']);
  });

  test('unknown match and bad seed are invalid references', () {
    final b = EventBuilder();
    final unknown = b.matchCompleted('m99');
    final swap = b.seedSwap(1, 9);
    final s = fold(['a', 'b', 'c', 'd'], [unknown, swap]);
    expect(codes(s.flags), ['invalid_value:${unknown.eventId}', 'invalid_value:${swap.eventId}']);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/stage/elimination_test.dart`
Expected: FAIL — `foldElimination` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/stage/elimination.dart`:
```dart
import '../bracket/structure.dart';
import '../events/event.dart';
import '../formats/bracket_params.dart';
import '../scoring/event_order.dart';
import '../scoring/ledger.dart';
import '../scoring/subject.dart';
import 'entry_status.dart';
import 'flags.dart';
import 'match_state.dart';

final class EliminationSnapshot {
  final String stageId;
  final BracketParams params;
  final int size;
  final List<String?> seeds;
  final Map<String, String> matchSlots;
  const EliminationSnapshot({
    required this.stageId,
    required this.params,
    required this.size,
    required this.seeds,
    required this.matchSlots,
  });
}

final class BracketMatch {
  final String matchId;
  final MatchSlot slot;
  final String? entry1;
  final String? entry2;
  final MatchResult result;
  const BracketMatch(this.matchId, this.slot, this.entry1, this.entry2, this.result);

  String? get winner => switch (result.winnerSide) {
        1 => entry1,
        2 => entry2,
        _ => null,
      };

  /// Проигравший решённого матча; null для bye и несыгранного.
  String? get loser => switch (result.winnerSide) {
        1 => entry2,
        2 => entry1,
        _ => null,
      };

  Map<String, Object?> toJson() => {
        'match_id': matchId,
        'slot': slot.key,
        'entry1': entry1,
        'entry2': entry2,
        'result': result.toJson(),
      };
}

final class EliminationState {
  final BracketStructure structure;
  final List<BracketMatch> matches;
  final List<StageFlag> flags;
  final List<StageFlag> notes;
  final Map<String, EntryStatus> statuses;
  final SubjectLedger ledger;
  const EliminationState({
    required this.structure,
    required this.matches,
    required this.flags,
    required this.notes,
    required this.statuses,
    required this.ledger,
  });

  BracketMatch bySlot(String key) => matches.firstWhere((m) => m.slot.key == key);

  Map<String, Object?> toJson() => {
        'matches': [for (final m in matches) m.toJson()],
        'flags': [for (final f in flags) f.toJson()],
        'notes': [for (final n in notes) n.toJson()],
      };
}

EliminationState foldElimination(EliminationSnapshot snap, Iterable<Event> events) {
  final structure = BracketStructure(snap.size, thirdPlace: snap.params.thirdPlace);
  final slotToMatch = {for (final e in snap.matchSlots.entries) e.value: e.key};
  for (final s in structure.slots) {
    if (!slotToMatch.containsKey(s.key)) {
      throw ArgumentError('snapshot has no match for slot ${s.key}');
    }
  }
  final seeds = List<String?>.generate(
    snap.size,
    (i) => i < snap.seeds.length ? snap.seeds[i] : null,
  );
  final status = {
    for (final s in seeds)
      if (s != null) s: EntryStatus.active,
  };
  bool knownMatch(String m) => snap.matchSlots.containsKey(m);

  final ledger = SubjectLedger(matchValueValidator(snap.params.match, snap.matchSlots.keys.toSet()));
  final flags = <StageFlag>[];
  final overrides = <String, String?>{};
  final completed = <String, Set<String>>{};
  final measured = <String, Map<int, (int, String)>>{};
  final judged = <String, (int, String)>{};
  final legacy = <String, String>{};
  // eventId → matchId для событий, которые может снять score.voided.
  final matchEventOf = <String, String>{};

  for (final e in orderEvents(events.where((e) => e.stageId == snap.stageId))) {
    final p = e.payload;
    switch (e.type) {
      case 'score.entered' || 'score.submitted' || 'score.corrected':
        ledger.apply(e);
      case 'score.voided':
        final target = e.supersedesEventId;
        final m = matchEventOf.remove(target);
        if (m == null) {
          ledger.apply(e);
        } else {
          completed[m]?.remove(target);
          measured[m]?.removeWhere((_, v) => v.$2 == target);
          if (judged[m]?.$2 == target) judged.remove(m);
        }
      case 'match.completed':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          (completed[m] ??= {}).add(e.eventId);
          matchEventOf[e.eventId] = m;
        }
      case 'shootoff.measured':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          (measured[m] ??= {})[p['side']! as int] = (p['distance_mm']! as int, e.eventId);
          matchEventOf[e.eventId] = m;
        }
      case 'shootoff.judged':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          judged[m] = (p['winner_side']! as int, e.eventId);
          matchEventOf[e.eventId] = m;
        }
      case 'match.legacy_result':
        final m = p['match_id']! as String;
        if (!knownMatch(m)) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          legacy[m] = p['winner_entry_id']! as String;
        }
      case 'entry.status_changed':
        final id = p['entry_id']! as String;
        if (status.containsKey(id)) {
          status[id] = EntryStatus.parse(p['status']! as String);
        } else {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        }
      case 'bracket.override':
        final m = p['match_id']! as String;
        final who = p['entry_id'] as String?;
        if (!knownMatch(m) || (who != null && !status.containsKey(who))) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          overrides['$m:${p['side']}'] = who;
        }
      case 'seed.swapped':
        final a = p['seed_a']! as int;
        final b = p['seed_b']! as int;
        if (a > snap.size || b > snap.size) {
          flags.add(StageFlag(FlagCode.invalidValue, e.eventId));
        } else {
          final t = seeds[a - 1];
          seeds[a - 1] = seeds[b - 1];
          seeds[b - 1] = t;
        }
    }
  }

  for (final s in ledger.subjects) {
    if (s.conflict) flags.add(StageFlag(FlagCode.scoreConflict, s.subject.key));
    if (s.invalid) flags.add(StageFlag(FlagCode.invalidValue, s.subject.key));
  }
  for (final id in ledger.orphanEventIds) {
    flags.add(StageFlag(FlagCode.invalidValue, id));
  }

  Set<String> scoredEntries(String matchId, int side) => {
        for (final s in ledger.subjects)
          if (switch (s.subject) {
            RoundSubject(matchId: final m, side: final sd) ||
            ShootoffSubject(matchId: final m, side: final sd) =>
              m == matchId && sd == side,
            EndSubject() => false,
          })
            ...s.entryIds,
      };

  final bySlot = <String, BracketMatch>{};
  final notes = <StageFlag>[];
  bool resolved(BracketMatch m) => m.result.status == 'decided' || m.result.status == 'void';
  for (final slot in structure.slots) {
    final matchId = slotToMatch[slot.key]!;
    final who = <int, String?>{};
    var sidePending = false;
    for (final side in const [1, 2]) {
      // Слоты идут по кругам, поэтому матч-источник уже посчитан.
      final (computed, sourcePending) = switch (structure.feed(slot, side)) {
        SeedFeed(:final seed) => (seeds[seed - 1], false),
        WinnerFeed(:final from) => (bySlot[from.key]!.winner, !resolved(bySlot[from.key]!)),
        LoserFeed(:final from) => (bySlot[from.key]!.loser, !resolved(bySlot[from.key]!)),
      };
      final scored = scoredEntries(matchId, side);
      final key = '$matchId:$side';
      final String? occupant;
      if (overrides.containsKey(key)) {
        occupant = overrides[key];
      } else if (scored.length == 1 && scored.first != computed) {
        occupant = scored.first;
      } else {
        occupant = computed;
      }
      if (scored.isNotEmpty && !(scored.length == 1 && scored.first == occupant)) {
        flags.add(StageFlag(FlagCode.bracketConflict, key));
      }
      if (occupant == null && sourcePending && !overrides.containsKey(key)) {
        sidePending = true;
      }
      who[side] = occupant;
    }
    bool available(String? id) => id != null && status[id] == EntryStatus.active;
    final result = decideMatch(
      MatchInputs(
        matchId: matchId,
        entry1: who[1],
        entry2: who[2],
        available1: available(who[1]),
        available2: available(who[2]),
        sidePending: sidePending,
        measuredMm: {for (final e in (measured[matchId] ?? {}).entries) e.key: e.value.$1},
        judgedWinnerSide: judged[matchId]?.$1,
        legacyWinnerEntry: legacy[matchId],
        completed: completed[matchId]?.isNotEmpty ?? false,
      ),
      snap.params.match,
      ledger,
    );
    flags.addAll(result.flags);
    notes.addAll(result.notes);
    bySlot[slot.key] = BracketMatch(matchId, slot, who[1], who[2], result);
  }

  return EliminationState(
    structure: structure,
    matches: [for (final s in structure.slots) bySlot[s.key]!],
    flags: sortedFlags(flags),
    notes: sortedFlags(notes),
    statuses: status,
    ledger: ledger,
  );
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/stage/elimination.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/stage/elimination_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): elimination fold with walkovers, bracket conflicts and overrides"
```

---

### Task 12: Итоговые места программы (с annul_all)

**Files:**
- Create: `packages/core/lib/src/ranking/final_ranking.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/ranking/final_ranking_test.dart`

**Interfaces:**
- Consumes: `QualificationState`, `StandingRow` (Task 8); `EliminationState`, `BracketMatch` (Task 11); `EntryStatus` (Task 7); `stableSorted` (Task 1).
- Produces:
  - `final class FinalPlace {String entryId; int? place; String basis; Map<String, Object?> toJson()}` — `basis`: `bracket | qualification | excluded`.
  - `List<FinalPlace>? finalRanking({required QualificationState qualification, EliminationState? elimination, required String dsqEffect})` — `null`, пока хоть один матч сетки не `decided` / `void`.

**Группы мест по порядку:**
1. Победитель финала.
2. Проигравший финала.
3. С боем за 3-е место — его победитель, затем проигравший. Без боя за 3-е — проигравшие полуфиналов делят место.
4. Проигравшие каждого более раннего круга (от поздних к ранним), каждый круг — общее место. У `void`-матча проигравшими считаются оба участника.
5. Не попавшие в сетку, у которых есть позиция в квалификации, — по этим позициям; равные позиции делят место. Сюда же попадают снявшиеся (`withdrawn`) и `dsq` при `forfeit_remaining`: в таблице квалификации они остаются со своим итогом (Task 8).
6. Без места (`excluded`): заявки без позиции в квалификации, то есть `dns`. `dsq` при `annul_all` не выводится вовсе.

**Нумерация:** место = 1 + число участников в предыдущих группах. При `annul_all` заявки `dsq` удаляются **до** нумерации, поэтому места ниже сдвигаются (§4.2). Внутри группы участники упорядочены по позиции квалификации — это только отображение, место у них общее.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/ranking/final_ranking_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

const qParams = QualificationParams(
  ends: 1,
  arrowsPerEnd: 6,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

BracketParams bParams({required bool third}) => BracketParams(
      size: const FixedBracketSize(4),
      thirdPlace: third,
      dsqEffect: 'annul_all',
      match: const MatchCumulativeParams(
        rounds: 1,
        arrowsPerRound: 1,
        arrowValues: [0, 1],
        input: 'per_arrow',
        entryMode: 'single',
        shootoff: [ArrowsPhase(arrows: 1, arrowValues: [0, 1])],
      ),
    );

/// a..f с суммами 6..1 → топ-4 в сетку.
QualificationState qualification() {
  final b = EventBuilder(stageId: 'q');
  const totals = {'a': 6, 'b': 5, 'c': 4, 'd': 3, 'e': 2, 'f': 1};
  return foldQualification(
    QualificationSnapshot(
      stageId: 'q',
      params: qParams,
      entryIds: totals.keys.toList(),
      advanceCount: 4,
    ),
    [
      for (final t in totals.entries)
        ...b.end(t.key, 1, [for (var i = 0; i < 6; i++) i < t.value ? 1 : 0]),
    ],
  );
}

List<Event> play(EventBuilder b, String m, String e1, String e2, int s1, int s2) => [
      ...b.round(m, 1, 1, e1, [s1]),
      ...b.round(m, 1, 2, e2, [s2]),
      b.matchCompleted(m),
    ];

EliminationState bracket(QualificationState q, List<Event> Function(EventBuilder) events,
    {bool third = true}) {
  final b = EventBuilder(stageId: 'e');
  return foldElimination(
    EliminationSnapshot(
      stageId: 'e',
      params: bParams(third: third),
      size: 4,
      seeds: q.seeds!,
      matchSlots: {
        'm11': 'r1:p1',
        'm12': 'r1:p2',
        'm21': 'r2:p1',
        if (third) 'm3': 'third',
      },
    ),
    events(b),
  );
}

List<List<Object?>> view(List<FinalPlace>? r) =>
    [for (final p in r!) [p.entryId, p.place, p.basis]];

void main() {
  final q = qualification();

  test('bracket places, then qualification for the rest', () {
    final e = bracket(q, (b) => [
          ...play(b, 'm11', 'a', 'd', 1, 0),
          ...play(b, 'm12', 'c', 'b', 0, 1),
          ...play(b, 'm21', 'a', 'b', 1, 0),
          ...play(b, 'm3', 'd', 'c', 0, 1),
        ]);
    expect(view(finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all')), [
      ['a', 1, 'bracket'],
      ['b', 2, 'bracket'],
      ['c', 3, 'bracket'],
      ['d', 4, 'bracket'],
      ['e', 5, 'qualification'],
      ['f', 6, 'qualification'],
    ]);
  });

  test('annul_all removes a disqualified winner and shifts places up', () {
    final e = bracket(q, (b) => [
          ...play(b, 'm11', 'a', 'd', 1, 0),
          ...play(b, 'm12', 'c', 'b', 0, 1),
          ...play(b, 'm21', 'a', 'b', 1, 0),
          ...play(b, 'm3', 'd', 'c', 0, 1),
          b.statusChanged('a', 'dsq'),
        ]);
    expect(view(finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all')), [
      ['b', 1, 'bracket'],
      ['c', 2, 'bracket'],
      ['d', 3, 'bracket'],
      ['e', 4, 'qualification'],
      ['f', 5, 'qualification'],
    ]);
  });

  test('without a third-place match semi-final losers share third', () {
    final e = bracket(q, third: false, (b) => [
          ...play(b, 'm11', 'a', 'd', 1, 0),
          ...play(b, 'm12', 'c', 'b', 0, 1),
          ...play(b, 'm21', 'a', 'b', 1, 0),
        ]);
    expect(view(finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all')), [
      ['a', 1, 'bracket'],
      ['b', 2, 'bracket'],
      ['c', 3, 'bracket'],
      ['d', 3, 'bracket'],
      ['e', 5, 'qualification'],
      ['f', 6, 'qualification'],
    ]);
  });

  test('incomplete bracket gives no ranking yet', () {
    final e = bracket(q, (b) => play(b, 'm11', 'a', 'd', 1, 0));
    expect(finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all'), isNull);
  });

  test('qualification only: shared positions share places; dns has no place', () {
    final b = EventBuilder(stageId: 'q');
    final state = foldQualification(
      const QualificationSnapshot(
        stageId: 'q',
        params: qParams,
        entryIds: ['a', 'b', 'c', 'd'],
        advanceCount: null,
      ),
      [
        ...b.end('a', 1, [1, 1, 1, 1, 1, 0]),
        ...b.end('b', 1, [1, 1, 0, 0, 0, 0]),
        ...b.end('c', 1, [1, 1, 0, 0, 0, 0]),
        b.statusChanged('d', 'dns'),
      ],
    );
    expect(view(finalRanking(qualification: state, dsqEffect: 'annul_all')), [
      ['a', 1, 'qualification'],
      ['b', 2, 'qualification'],
      ['c', 2, 'qualification'],
      ['d', null, 'excluded'],
    ]);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/ranking/final_ranking_test.dart`
Expected: FAIL — `finalRanking` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/ranking/final_ranking.dart`:
```dart
import '../stage/elimination.dart';
import '../stage/entry_status.dart';
import '../stage/qualification.dart';
import '../util/stable_sort.dart';

final class FinalPlace {
  final String entryId;
  final int? place;

  /// bracket | qualification | excluded
  final String basis;
  const FinalPlace(this.entryId, this.place, this.basis);

  Map<String, Object?> toJson() => {'entry_id': entryId, 'place': place, 'basis': basis};
}

List<FinalPlace>? finalRanking({
  required QualificationState qualification,
  EliminationState? elimination,
  required String dsqEffect,
}) {
  final status = <String, EntryStatus>{
    for (final r in qualification.standings) r.entryId: r.status,
    if (elimination != null) ...elimination.statuses,
  };
  bool removed(String id) => dsqEffect == 'annul_all' && status[id] == EntryStatus.dsq;
  final qualPos = {for (final r in qualification.standings) r.entryId: r.position};
  const unranked = 1 << 30;
  List<String> byQual(Iterable<String> ids) =>
      stableSorted(ids, (a, b) => (qualPos[a] ?? unranked).compareTo(qualPos[b] ?? unranked));

  final groups = <(List<String>, String)>[];
  final inBracket = <String>{};

  if (elimination != null) {
    final unresolved = elimination.matches
        .any((m) => m.result.status != 'decided' && m.result.status != 'void');
    if (unresolved) return null;
    final s = elimination.structure;
    List<String> losers(Iterable<BracketMatch> ms) => [
          for (final m in ms)
            ...(m.result.status == 'void' ? [m.entry1, m.entry2] : [m.loser])
                .whereType<String>(),
        ];
    Iterable<BracketMatch> round(int r) =>
        elimination.matches.where((m) => !m.slot.third && m.slot.round == r);

    final fin = elimination.bySlot('r${s.rounds}:p1');
    groups.add(([if (fin.winner != null) fin.winner!], 'bracket'));
    groups.add((losers([fin]), 'bracket'));
    var firstUnplacedRound = s.rounds - 1;
    if (s.rounds >= 2) {
      if (s.thirdPlace) {
        final third = elimination.bySlot('third');
        groups.add(([if (third.winner != null) third.winner!], 'bracket'));
        groups.add((losers([third]), 'bracket'));
      } else {
        groups.add((byQual(losers(round(s.rounds - 1))), 'bracket'));
      }
      firstUnplacedRound = s.rounds - 2;
    }
    for (var r = firstUnplacedRound; r >= 1; r--) {
      groups.add((byQual(losers(round(r))), 'bracket'));
    }
    inBracket.addAll(elimination.statuses.keys);
  }

  // Не прошедшие в сетку: по позициям квалификации, равные делят место.
  final rest = [
    for (final r in qualification.standings)
      if (r.position != null && !inBracket.contains(r.entryId)) r,
  ];
  for (var i = 0; i < rest.length;) {
    var j = i + 1;
    while (j < rest.length && rest[j].position == rest[i].position) {
      j++;
    }
    groups.add(([for (final r in rest.sublist(i, j)) r.entryId], 'qualification'));
    i = j;
  }

  final out = <FinalPlace>[];
  var placed = 0;
  for (final (members, basis) in groups) {
    final kept = [
      for (final id in members)
        if (!removed(id)) id,
    ];
    if (kept.isEmpty) continue;
    for (final id in kept) {
      out.add(FinalPlace(id, placed + 1, basis));
    }
    placed += kept.length;
  }
  for (final r in qualification.standings) {
    if (r.position == null && !inBracket.contains(r.entryId) && !removed(r.entryId)) {
      out.add(FinalPlace(r.entryId, null, 'excluded'));
    }
  }
  return out;
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/ranking/final_ranking.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/ranking/final_ranking_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): final ranking with annul_all place shifting"
```

---

### Task 13: Командный зачёт (medals / points_by_place)

**Files:**
- Create: `packages/core/lib/src/ranking/team_standing.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/ranking/team_standing_test.dart`

**Interfaces:**
- Consumes: `TeamStandingParams` (Task 5); `FinalPlace` (Task 12); `stableSorted`, `compareIntLists` (Task 1).
- Produces:
  - `final class TeamRow {String groupKey; int rank; List<int> medals; int points; Map<String, Object?> toJson()}`.
  - `List<TeamRow> teamStanding({required TeamStandingParams params, required List<List<FinalPlace>> competitions, required Map<String, String> groupOfEntry})`.

**Правила:**
- **`medals`**: место 1 → золото, 2 → серебро, 3 → бронза. Без боя за 3-е место бронзу получают оба. Сортировка по (золото, серебро, бронза) по убыванию.
- **`points_by_place`**: очки `points[place-1]`, для мест за пределами таблицы — 0. `best_n` — лучшие N результатов группы **в каждой программе**. Сортировка по сумме очков.
- **Кто попадает в таблицу:** только группы с ненулевым результатом.
- **Равенство → общее место (`rank`).** Порядок строк внутри равенства — по `groupKey`, только для отображения. Правила «по названию» нет (§4.3).

Правило ALTYN ORDA — открытый вопрос §10 п.5. Шаблон поддерживает оба режима, режим выбирается параметром.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/ranking/team_standing_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const group = {
  'a': 'KAZ', 'b': 'KGZ', 'c': 'KAZ', 'd': 'MNG', 'e': 'KAZ',
  'x': 'KGZ', 'y': 'KAZ', 'z': 'MNG', 'w': 'UZB',
};

final comp1 = [
  const FinalPlace('a', 1, 'bracket'),
  const FinalPlace('b', 2, 'bracket'),
  const FinalPlace('c', 3, 'bracket'),
  const FinalPlace('d', 4, 'bracket'),
  const FinalPlace('e', 5, 'qualification'),
];
final comp2 = [
  const FinalPlace('x', 1, 'bracket'),
  const FinalPlace('y', 2, 'bracket'),
  const FinalPlace('z', 3, 'bracket'),
  const FinalPlace('w', 3, 'bracket'), // без боя за 3-е — две бронзы
];

List<List<Object?>> view(List<TeamRow> rows) =>
    [for (final r in rows) [r.groupKey, r.rank, r.medals, r.points]];

void main() {
  test('medal table', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    expect(view(rows), [
      ['KAZ', 1, [1, 1, 1], 0],
      ['KGZ', 2, [1, 1, 0], 0],
      ['MNG', 3, [0, 0, 1], 0],
      ['UZB', 3, [0, 0, 1], 0],
    ]);
  });

  test('points by place with best_n per competition', () {
    final rows = teamStanding(
      params: const TeamStandingParams(
        groupBy: 'country',
        mode: 'points_by_place',
        points: [10, 8, 6, 4],
        bestN: 1,
      ),
      competitions: [comp1, comp2],
      groupOfEntry: group,
    );
    // KAZ: comp1 лучшие из {10, 6, 0} → 10; comp2 {8} → 8; итого 18.
    // KGZ: 8 + 10 = 18. MNG: 4 + 6 = 10. UZB: 6.
    expect(view(rows), [
      ['KAZ', 1, [0, 0, 0], 18],
      ['KGZ', 1, [0, 0, 0], 18],
      ['MNG', 3, [0, 0, 0], 10],
      ['UZB', 4, [0, 0, 0], 6],
    ]);
  });

  test('entries without a group or without a place are ignored', () {
    final rows = teamStanding(
      params: const TeamStandingParams(groupBy: 'country', mode: 'medals'),
      competitions: [
        [const FinalPlace('nobody', 1, 'bracket'), const FinalPlace('a', null, 'excluded')],
      ],
      groupOfEntry: group,
    );
    expect(rows, isEmpty);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/ranking/team_standing_test.dart`
Expected: FAIL — `teamStanding` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/ranking/team_standing.dart`:
```dart
import '../formats/team_params.dart';
import '../util/stable_sort.dart';
import 'final_ranking.dart';

final class TeamRow {
  final String groupKey;
  final int rank;
  final List<int> medals;
  final int points;
  const TeamRow(this.groupKey, this.rank, this.medals, this.points);

  Map<String, Object?> toJson() =>
      {'group_key': groupKey, 'rank': rank, 'medals': medals, 'points': points};
}

List<TeamRow> teamStanding({
  required TeamStandingParams params,
  required List<List<FinalPlace>> competitions,
  required Map<String, String> groupOfEntry,
}) {
  final medals = <String, List<int>>{};
  final points = <String, int>{};
  final isMedals = params.mode == 'medals';

  for (final comp in competitions) {
    if (isMedals) {
      for (final fp in comp) {
        final g = groupOfEntry[fp.entryId];
        final place = fp.place;
        if (g == null || place == null || place > 3) continue;
        (medals[g] ??= [0, 0, 0])[place - 1]++;
      }
    } else {
      final table = params.points!;
      final perGroup = <String, List<int>>{};
      for (final fp in comp) {
        final g = groupOfEntry[fp.entryId];
        final place = fp.place;
        if (g == null || place == null) continue;
        final pts = place <= table.length ? table[place - 1] : 0;
        if (pts > 0) (perGroup[g] ??= []).add(pts);
      }
      for (final e in perGroup.entries) {
        final best = stableSorted(e.value, (a, b) => b.compareTo(a));
        final take = params.bestN == null ? best : best.take(params.bestN!);
        points[e.key] = (points[e.key] ?? 0) + take.fold(0, (a, b) => a + b);
      }
    }
  }

  final keys = isMedals ? medals.keys : points.keys.where((k) => points[k]! > 0);
  List<int> vector(String g) => isMedals ? medals[g]! : [points[g]!];
  final ordered = stableSorted(
    stableSorted(keys, (a, b) => a.compareTo(b)),
    (a, b) => compareIntLists(vector(b), vector(a)),
  );

  final rows = <TeamRow>[];
  for (var i = 0; i < ordered.length; i++) {
    final g = ordered[i];
    final rank = i > 0 && compareIntLists(vector(g), vector(ordered[i - 1])) == 0
        ? rows[i - 1].rank
        : i + 1;
    rows.add(TeamRow(g, rank, isMedals ? medals[g]! : const [0, 0, 0], points[g] ?? 0));
  }
  return rows;
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/ranking/team_standing.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/ranking/team_standing_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): team standing in medals and points_by_place modes"
```

---

### Task 14: validateEvent — проверка события до постановки в очередь

**Files:**
- Create: `packages/core/lib/src/validate_event.dart`
- Modify: `packages/core/lib/nysana_core.dart`
- Test: `packages/core/test/validate_event_test.dart`

**Interfaces:**
- Consumes: `Event` (Task 4), `eventCatalog`, `validatePayload` (Task 4), `ValueValidator`, `parseSubject`, `parseValue` (Task 7), `qualificationValueValidator` (Task 8), `matchValueValidator` (Task 10).
- Produces:
  - `sealed class EventCheck`; `EventOk`; `EventInvalid {List<String> reasons}`.
  - `const Set<String> legacyImportTypes` — список типов роли `nysana_import` из §2.2.
  - `EventCheck validateEvent(Event e, {ValueValidator? values})`.

Проверка — то, что клиент и воркер знают без БД. Права, аренда и блокировки остаются за триггером (подпроект 2).

**Причины:**
- ошибки схемы payload (строки `$.path: message`);
- `not_enabled_in_v1`;
- `legacy_only` — тип только для импорта, а `source` другой;
- `not_allowed_for_legacy_import` — `source: legacy_import` у типа вне `legacyImportTypes`;
- `draw_not_allowed_for_legacy_import`;
- `paper_requires_on_behalf_of`;
- для `score.entered` при заданном `values` — код из валидатора значений.

- [ ] **Step 1: Написать падающий тест**

`packages/core/test/validate_event_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

const entry = '00000000-0000-7000-8000-000000000001';
const match = '00000000-0000-7000-8000-000000000002';

Event ev(String type, Map<String, Object?> payload,
        {String source = 'device', String? onBehalfOf}) =>
    Event(
      eventId: 'e1',
      type: type,
      stageId: 's',
      authorPersonId: 'p',
      onBehalfOfPersonId: onBehalfOf,
      source: source,
      effectiveAtMs: 0,
      payload: payload,
    );

Map<String, Object?> entered(List<int?> a) => {
      'subject': {'subject': 'end', 'entry_id': entry, 'end': 1},
      'value': {'kind': 'arrows', 'arrows': a},
    };

List<String> reasons(EventCheck c) => switch (c) {
      EventOk() => const [],
      EventInvalid(:final reasons) => reasons,
    };

void main() {
  const p = QualificationParams(
    ends: 7,
    arrowsPerEnd: 9,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    tiebreak: [TotalTb()],
  );
  final values = qualificationValueValidator(p, {entry});

  test('valid entry passes', () {
    expect(validateEvent(ev('score.entered', entered([1, 0, 1])), values: values),
        isA<EventOk>());
  });

  test('schema, v1 and legacy rules', () {
    expect(reasons(validateEvent(ev('score.voided', {}))), ['\$.reason_code: required']);
    expect(reasons(validateEvent(ev('appeal.filed', {'appeal_id': entry, 'protest_id': match}))),
        ['not_enabled_in_v1']);
    expect(
        reasons(validateEvent(
            ev('match.legacy_result', {'match_id': match, 'winner_entry_id': entry}))),
        ['legacy_only']);
    expect(
        reasons(validateEvent(ev('score.voided', {'reason_code': 'x'}, source: 'legacy_import'))),
        ['not_allowed_for_legacy_import']);
    expect(
      reasons(validateEvent(ev(
          'tie.resolved',
          {
            'groups': [
              {
                'group_key': 'tb:1',
                'members': [entry, match],
                'order': [match, entry],
                'method': 'draw',
                'reason_code': 'x',
              },
            ],
          },
          source: 'legacy_import'))),
      ['draw_not_allowed_for_legacy_import'],
    );
  });

  test('paper entry must name the judge', () {
    expect(reasons(validateEvent(ev('score.entered', entered([1]), source: 'paper'))),
        ['paper_requires_on_behalf_of']);
    expect(
        validateEvent(ev('score.entered', entered([1]), source: 'paper', onBehalfOf: 'j')),
        isA<EventOk>());
  });

  test('value validator catches arrows the schema allows', () {
    expect(reasons(validateEvent(ev('score.entered', entered([2])), values: values)),
        ['arrow_value_not_allowed']);
    expect(
        reasons(validateEvent(ev('score.entered', entered(List.filled(10, 1))), values: values)),
        ['too_many_arrows']);
  });
}
```

- [ ] **Step 2: Запустить — убедиться, что падает**

Run: `dart test -p vm test/validate_event_test.dart`
Expected: FAIL — `validateEvent` не определена.

- [ ] **Step 3: Реализовать**

`packages/core/lib/src/validate_event.dart`:
```dart
import 'events/catalog.dart';
import 'events/event.dart';
import 'scoring/ledger.dart';
import 'scoring/score_value.dart';
import 'scoring/subject.dart';

sealed class EventCheck {
  const EventCheck();
}

final class EventOk extends EventCheck {
  const EventOk();
}

final class EventInvalid extends EventCheck {
  final List<String> reasons;
  const EventInvalid(this.reasons);
}

/// Типы, которые может писать роль nysana_import (§2.2).
const Set<String> legacyImportTypes = {
  'score.entered',
  'score.submitted',
  'confirmation.recorded',
  'tie.resolved',
  'stage.started',
  'match.legacy_result',
  'protest.filed',
  'protest.legacy_decided',
  'stage.legacy_certified',
};

/// Проверка без БД: схема, срез v1, правила импорта, бумажный ввод,
/// значение стрел. Права и аренду проверяет триггер приёма.
EventCheck validateEvent(Event e, {ValueValidator? values}) {
  final reasons = [...validatePayload(e.type, e.payload)];
  final spec = eventCatalog[e.type];
  if (spec != null) {
    if (!spec.enabledInV1) reasons.add('not_enabled_in_v1');
    if (spec.legacyOnly && e.source != 'legacy_import') reasons.add('legacy_only');
  }
  if (e.source == 'legacy_import') {
    if (!legacyImportTypes.contains(e.type)) {
      reasons.add('not_allowed_for_legacy_import');
    } else if (e.type == 'tie.resolved' && reasons.isEmpty) {
      final groups = (e.payload['groups']! as List).cast<Map<String, Object?>>();
      if (groups.any((g) => g['method'] == 'draw')) {
        reasons.add('draw_not_allowed_for_legacy_import');
      }
    }
  }
  if (e.source == 'paper' && e.onBehalfOfPersonId == null) {
    reasons.add('paper_requires_on_behalf_of');
  }
  if (reasons.isEmpty && values != null && e.type == 'score.entered') {
    final r = values(
      parseSubject(e.payload['subject']! as Map<String, Object?>),
      parseValue(e.payload['value']! as Map<String, Object?>),
    );
    if (r != null) reasons.add(r);
  }
  return reasons.isEmpty ? const EventOk() : EventInvalid(reasons);
}
```

В `lib/nysana_core.dart` добавить:
```dart
export 'src/validate_event.dart';
```

- [ ] **Step 4: Прогнать тесты**

Run: `dart test -p vm,chrome test/validate_event_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): validateEvent pre-queue checks"
```

---

### Task 15: Детерминизм — свойства, golden-дайджесты VM↔JS, правила исходников

**Files:**
- Create: `packages/core/test/support/scenarios.dart`
- Create: `packages/core/tool/gen_golden_digests.dart`
- Create: `packages/core/test/golden/digests.g.dart` (генерируется)
- Create: `packages/core/test/determinism/properties_test.dart`, `golden_digests_test.dart`, `source_rules_test.dart`
- Modify: `README.md`

**Interfaces:**
- Consumes: всё публичное API Tasks 1–14; `EventBuilder` (Task 7).
- Produces:
  - `String uuidN(int n)`;
  - `Map<String, String> generatedMatchSlots(BracketStructure s)` (`m-<slot>` → слот);
  - `List<Event> simulateBracket(EliminationSnapshot snap, EventBuilder b, int Function(String matchId) pickWinnerSide)`;
  - `Map<String, Object?> scenarioOutputs()`;
  - `const Map<String, String> goldenDigests` (сгенерирован на VM).

Ядро в v1 даёт полную свёртку этапа; кеширование и пошаговое применение — дело воркера (подпроект 3). Свойства здесь фиксируют то, на что воркер опирается (§8.1, Review Focus 4):
1. **Порядок входного списка не важен.**
2. **Дубликаты ничего не меняют.**
3. **Порядок между единицами не важен.** Переименование `unit_id` меняет порядок сортировки между разными единицами, но не внутри единицы — итог обязан остаться тем же.

- [ ] **Step 1: Сценарии и симулятор сетки**

`packages/core/test/support/scenarios.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';

import 'event_builder.dart';

String uuidN(int n) => '00000000-0000-7000-8000-${n.toRadixString(16).padLeft(12, '0')}';

Map<String, String> generatedMatchSlots(BracketStructure s) =>
    {for (final slot in s.slots) 'm-${slot.key}': slot.key};

/// Доигрывает сетку: каждый готовый матч решается по очкам, победитель —
/// [pickWinnerSide]; у победителя все стрелы 1, у проигравшего последняя 0.
List<Event> simulateBracket(
  EliminationSnapshot snap,
  EventBuilder b,
  int Function(String matchId) pickWinnerSide,
) {
  final m = snap.params.match;
  final win = List<int?>.filled(m.arrowsPerRound, 1);
  final lose = [...List<int?>.filled(m.arrowsPerRound - 1, 1), 0];
  final events = <Event>[];
  for (var guard = 0; guard < 64; guard++) {
    final state = foldElimination(snap, events);
    final playable = [
      for (final x in state.matches)
        if (x.result.status == 'pending' && x.entry1 != null && x.entry2 != null) x,
    ];
    if (playable.isEmpty) break;
    for (final x in playable) {
      final w = pickWinnerSide(x.matchId);
      for (var r = 1; r <= m.rounds; r++) {
        events
          ..addAll(b.round(x.matchId, r, 1, x.entry1!, w == 1 ? win : lose))
          ..addAll(b.round(x.matchId, r, 2, x.entry2!, w == 2 ? win : lose));
      }
      events.add(b.matchCompleted(x.matchId));
    }
  }
  return events;
}

/// Полный сценарий на черновике пресета Пута: 12 заявок, квалификация
/// 7×9, разрешение всех групп равных, сетка 32 (с bye), итоговые места,
/// медальный и очковый зачёт. Только ключи, без имён.
Map<String, Object?> scenarioOutputs() {
  final discipline = (parseDisciplineParams(
    altynOrdaPresetDrafts.firstWhere((d) => d.key == 'puta').params,
  ) as ParamsOk<DisciplineParams>)
      .value;
  final entries = [for (var i = 1; i <= 12; i++) uuidN(i)];

  // Квалификация.
  final qb = EventBuilder(stageId: 'q');
  final qEvents = <Event>[
    for (var i = 0; i < entries.length; i++)
      for (var end = 1; end <= 7; end++)
        ...qb.end(entries[i], end, [
          for (var a = 0; a < 9; a++) (i * 7 + end * 3 + a) % 5 == 0 ? 0 : 1,
        ]),
  ];
  final qSnap = QualificationSnapshot(
    stageId: 'q',
    params: discipline.qualification,
    entryIds: entries,
    advanceCount: 32,
    dsqEffect: discipline.bracket!.dsqEffect,
  );
  var q = foldQualification(qSnap, qEvents);
  final pending = [
    for (final g in q.tieGroups)
      if (g.needsResolution && g.state != 'resolved')
        {
          'group_key': g.key,
          'members': g.members,
          'order': g.members.reversed.toList(),
          'method': 'protocol',
          'reason_code': 'scenario',
        },
  ];
  if (pending.isNotEmpty) {
    qEvents.add(qb.tieResolved(pending));
    q = foldQualification(qSnap, qEvents);
  }

  // Сетка.
  final structure = BracketStructure(32, thirdPlace: true);
  final eSnap = EliminationSnapshot(
    stageId: 'e',
    params: discipline.bracket!,
    size: 32,
    seeds: q.seeds!,
    matchSlots: generatedMatchSlots(structure),
  );
  final eb = EventBuilder(stageId: 'e');
  // Сумма кодовых единиц одинакова на всех платформах (hashCode — нет).
  final eEvents = simulateBracket(
    eSnap,
    eb,
    (id) => id.codeUnits.fold(0, (a, c) => a + c).isEven ? 1 : 2,
  );
  final e = foldElimination(eSnap, eEvents);

  final ranking = finalRanking(qualification: q, elimination: e, dsqEffect: 'annul_all')!;
  final groups = {for (var i = 0; i < entries.length; i++) entries[i]: 'G${i % 3}'};
  final medals = teamStanding(
    params: const TeamStandingParams(groupBy: 'delegation', mode: 'medals'),
    competitions: [ranking],
    groupOfEntry: groups,
  );
  final points = teamStanding(
    params: const TeamStandingParams(
      groupBy: 'delegation',
      mode: 'points_by_place',
      points: [10, 8, 6, 5, 4, 3, 2, 1],
      bestN: 2,
    ),
    competitions: [ranking],
    groupOfEntry: groups,
  );

  return {
    'qualification': q.toJson(),
    'elimination': e.toJson(),
    'final_ranking': [for (final p in ranking) p.toJson()],
    'team_medals': [for (final r in medals) r.toJson()],
    'team_points': [for (final r in points) r.toJson()],
  };
}
```

- [ ] **Step 2: Генератор golden-дайджестов и тест VM↔JS**

`packages/core/tool/gen_golden_digests.dart`:
```dart
import 'dart:io';

import 'package:nysana_core/nysana_core.dart';

import '../test/support/scenarios.dart';

/// Считает дайджесты сценариев на Dart VM и пишет их в
/// test/golden/digests.g.dart. Тест golden_digests_test.dart сверяет с
/// ними и VM, и chrome — так проверяется совпадение платформ (§4.5).
void main() {
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/gen_golden_digests.dart on the Dart VM. Do not edit.')
    ..writeln('const Map<String, String> goldenDigests = {');
  for (final e in scenarioOutputs().entries) {
    out.writeln("  '${e.key}': '${digestOf(e.value)}',");
  }
  out.writeln('};');
  File('test/golden/digests.g.dart').writeAsStringSync(out.toString());
  stdout.writeln('test/golden/digests.g.dart updated');
}
```

`packages/core/test/determinism/golden_digests_test.dart`:
```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../golden/digests.g.dart';
import '../support/scenarios.dart';

void main() {
  final outputs = scenarioOutputs();

  test('scenario is complete and clean', () {
    final q = outputs['qualification']! as Map<String, Object?>;
    final e = outputs['elimination']! as Map<String, Object?>;
    expect(q['flags'], isEmpty);
    expect(e['flags'], isEmpty);
    expect(outputs['final_ranking'], hasLength(12));
  });

  test('digests on this platform equal the VM golden', () {
    expect(outputs.keys.toSet(), goldenDigests.keys.toSet());
    for (final entry in outputs.entries) {
      expect(digestOf(entry.value), goldenDigests[entry.key], reason: entry.key);
    }
  });
}
```

Run: `dart run tool/gen_golden_digests.dart; dart test -p vm,chrome test/determinism/golden_digests_test.dart`
Expected: PASS на обеих платформах. Если chrome не совпадает с VM — это баг ядра (нарушено правило §4.5). Искать `double`, `hashCode`, нестабильную сортировку или итерацию неупорядоченной коллекции в `lib/`. Перегенерировать golden, чтобы тест прошёл, нельзя.

- [ ] **Step 3: Свойства на случайных журналах**

`packages/core/test/determinism/properties_test.dart`:
```dart
import 'dart:math';

import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';
import '../support/scenarios.dart';

const qp = QualificationParams(
  ends: 3,
  arrowsPerEnd: 3,
  arrowValues: [0, 1],
  input: 'per_arrow',
  entryMode: 'single',
  tiebreak: [TotalTb(), MarkerTb('shootoff')],
);

const bp = BracketParams(
  size: FixedBracketSize(8),
  thirdPlace: true,
  dsqEffect: 'annul_all',
  match: MatchCumulativeParams(
    rounds: 2,
    arrowsPerRound: 3,
    arrowValues: [0, 1],
    input: 'per_arrow',
    entryMode: 'single',
    shootoff: [ArrowsPhase(arrows: 1, arrowValues: [0, 1])],
  ),
);

Event withUnit(Event e, String? unit) => Event(
      eventId: e.eventId,
      type: e.type,
      stageId: e.stageId,
      unitId: unit,
      authorPersonId: e.authorPersonId,
      onBehalfOfPersonId: e.onBehalfOfPersonId,
      source: e.source,
      supersedesEventId: e.supersedesEventId,
      authorityRef: e.authorityRef,
      unitEventNo: e.unitEventNo,
      stageEventNo: e.stageEventNo,
      stageEventNoSeen: e.stageEventNoSeen,
      effectiveAtMs: e.effectiveAtMs,
      payload: e.payload,
    );

List<Event> randomQualification(Random r, EventBuilder b, List<String> entries) {
  List<int?> arrows() => [for (var i = 0; i < 3; i++) r.nextBool() ? 1 : 0];
  final events = <Event>[];
  for (final e in entries) {
    for (var end = 1; end <= 3; end++) {
      final first = b.endArrows(e, end, arrows());
      events.add(first);
      if (r.nextInt(8) == 0) events.add(b.endArrows(e, end, arrows(), author: 'judge-2'));
      if (r.nextInt(8) == 0) events.add(b.correct(first, {'kind': 'arrows', 'arrows': arrows()}));
      events.add(b.endSubmit(e, end));
    }
  }
  if (r.nextBool()) events.add(b.statusChanged(entries[r.nextInt(entries.length)], 'dns'));
  return events;
}

/// Три свойства из заголовка задачи для одной свёртки.
void checkProperties(Random r, List<Event> events, String Function(List<Event>) digest) {
  final base = digest(events);
  final shuffled = [...events]..shuffle(r);
  expect(digest(shuffled), base, reason: 'input order');
  final dupes = [...events, for (final e in events) if (r.nextInt(4) == 0) e];
  expect(digest(dupes), base, reason: 'duplicates');
  final rename = <String, String>{};
  final renamed = [
    for (final e in events)
      e.unitId == null
          ? e
          : withUnit(e, rename.putIfAbsent(e.unitId!, () => 'u${r.nextInt(1 << 30)}-${e.unitId}')),
  ];
  expect(digest(renamed), base, reason: 'cross-unit order');
}

void main() {
  final entries = [for (var i = 1; i <= 10; i++) uuidN(i)];

  test('qualification fold is order-, duplicate- and unit-order-independent', () {
    for (var seed = 0; seed < 200; seed++) {
      final r = Random(seed);
      final events = randomQualification(r, EventBuilder(stageId: 'q'), entries);
      final snap = QualificationSnapshot(
        stageId: 'q',
        params: qp,
        entryIds: entries,
        advanceCount: 4,
      );
      checkProperties(r, events, (es) => digestOf(foldQualification(snap, es).toJson()));
    }
  });

  test('elimination fold is order-, duplicate- and unit-order-independent', () {
    final structure = BracketStructure(8, thirdPlace: true);
    for (var seed = 0; seed < 100; seed++) {
      final r = Random(seed);
      final seeds = [...entries.take(8)]..shuffle(r);
      final snap = EliminationSnapshot(
        stageId: 'e',
        params: bp,
        size: 8,
        seeds: seeds,
        matchSlots: generatedMatchSlots(structure),
      );
      final events = simulateBracket(snap, EventBuilder(stageId: 'e'), (_) => r.nextInt(2) + 1);
      checkProperties(r, events, (es) => digestOf(foldElimination(snap, es).toJson()));
    }
  });
}
```

Run: `dart test -p vm,chrome test/determinism/properties_test.dart`
Expected: PASS.

- [ ] **Step 4: Правила исходников (Global Constraints)**

`packages/core/test/determinism/source_rules_test.dart`:
```dart
@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

/// §4.5: в lib/ нет double, List.sort, времени, случайности, ввода-вывода
/// и hashCode. Строковые литералы и комментарии не проверяются.
void main() {
  final forbidden = {
    r'\bdouble\b': 'double',
    r'\.sort\(': 'List.sort (use stableSorted)',
    r'DateTime\.now': 'DateTime.now',
    r'\bRandom\b': 'Random',
    r'dart:io': 'dart:io',
    r'dart:html': 'dart:html',
    r'\bhashCode\b': 'hashCode',
  };

  test('lib/ follows determinism rules', () {
    final violations = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i]
            .replaceAll(RegExp(r"'[^']*'"), "''")
            .replaceAll(RegExp(r'"[^"]*"'), '""')
            .replaceFirst(RegExp(r'//.*$'), '');
        for (final p in forbidden.entries) {
          if (RegExp(p.key).hasMatch(code)) {
            violations.add('${f.path}:${i + 1}: ${p.value}');
          }
        }
      }
    }
    expect(violations, isEmpty);
  });
}
```

Run: `dart test -p vm test/determinism/source_rules_test.dart`
Expected: PASS.

- [ ] **Step 5: Полный прогон и README**

Run (в `packages/core`): `dart analyze; dart test -p vm,chrome`
Expected: `No issues found!` и все тесты PASS на обеих платформах.

Дописать в `README.md`:
````markdown
## nysana_core — проверки

```
cd packages/core
dart pub get
dart analyze
dart test -p vm,chrome
dart run tool/export_schemas.dart build/schemas      # схемы для миграций (подпроект 2)
dart run tool/export_schemas.dart test/golden        # обновить снимок схем (осознанно!)
dart run tool/gen_golden_digests.dart                # обновить golden-дайджесты (только при намеренном изменении итогов)
```
````

- [ ] **Step 6: Commit**

```bash
git add README.md packages/core
git commit -m "test(core): determinism properties, VM/JS golden digests, source rules"
```

---

## Что этот план сознательно не делает

- **Фиксация пресетов @1.** Требует precheck (подпроект 5) и закрытия вопросов §10. Черновики помечены `frozen: false`.
- **Пошаговое кеширование свёртки** — это забота воркера (подпроект 3). Ядро даёт полную свёртку этапа, свойства из Task 15 гарантируют, что на неё можно опираться.
- **Протесты, коллегия, подписи, аренда, права, окна протеста** — это триггер и БД (подпроект 2). Ядро только описывает их payload в каталоге.
- **Функции «после v1»**: двойной ввод, апелляции, `match.sets`, Орта Азия, командные программы. Они есть в каталоге и параметрах, но отклоняются с `not_enabled_in_v1` / `enabledInV1: false`.
- **Перестрелка на границе квалификации со счётом.** В v1 порядок группы задаёт только `tie.resolved` (`method: shootoff`) — §4.3.
