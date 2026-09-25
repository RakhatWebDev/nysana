### Task 2: Права и правила типов событий в ядре; `reason_code` в фильтре карантина

**Files:**
- Create: `packages/core/lib/src/access/permissions.dart`
- Create: `packages/core/test/access/permissions_test.dart`
- Modify: `packages/core/lib/nysana_core.dart` (экспорт)
- Modify: `packages/core/lib/src/events/payloads.dart:235` (`'reason'` → `'reason_code'`)
- Modify: `packages/core/test/golden/event_payload_schemas.json` (перегенерация)

**Interfaces:**
- Consumes: `eventCatalog` (`lib/src/events/catalog.dart`).
- Produces:
  - `enum Permission { … }` с полем `String wire` — 28 значений §2.2;
  - `enum LockClass { unit, matchUnits, stageExclusive, disciplineRow, disciplineStages, quarantine, timer, byTarget }` с `wire`: `unit`, `match_units`, `stage_exclusive`, `discipline_row`, `discipline_stages`, `quarantine`, `timer`, `by_target`;
  - `enum EventLevel { unit, match, stage, tournament, byTarget }` с `wire`: `unit`, `match`, `stage`, `tournament`, `by_target`;
  - `final class EventTypeRule { Permission? permission; Permission? altPermission; LockClass lock; EventLevel level; }`;
  - `const Map<String, EventTypeRule> eventTypeRules` — ключи совпадают с `eventCatalog`.

  `by_target` — уровень и блокировку `score.corrected`/`score.voided` определяет цель (дополнение §6.3).

- [ ] **Step 1: Write the failing test**

`packages/core/test/access/permissions_test.dart`:

```dart
import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('permission wire names are exactly the spec §2.2 list', () {
    expect(Permission.values.map((p) => p.wire).toList(), [
      'tournament.configure', 'rules.approve', 'rules.reapprove',
      'staff.manage', 'entry.submit', 'entry.approve',
      'entry.status_change', 'draw.manage', 'score.write', 'score.correct',
      'score.enter_on_behalf', 'confirmation.record', 'tie.resolve',
      'stage.start', 'stage.protest_window', 'stage.validate',
      'result.certify', 'certification.revoke', 'result.publish',
      'bracket.override', 'protest.file', 'protest.sign', 'appeal.decide',
      'timer.control', 'broadcast.control', 'quarantine.resolve',
      'delegation.read', 'protocol.export',
    ]);
  });

  test('every catalog type has exactly one rule', () {
    expect(eventTypeRules.keys.toSet(), eventCatalog.keys.toSet());
  });

  test('legacy-only types need no permission, all others need one', () {
    for (final e in eventCatalog.entries) {
      final rule = eventTypeRules[e.key]!;
      expect(
        rule.permission == null,
        e.value.legacyOnly,
        reason: e.key,
      );
    }
  });

  test('spec §2.2 table rows', () {
    expect(eventTypeRules['score.entered']!.permission, Permission.scoreWrite);
    expect(eventTypeRules['score.entered']!.altPermission,
        Permission.scoreEnterOnBehalf);
    expect(eventTypeRules['match.completed']!.altPermission,
        Permission.scoreCorrect);
    expect(eventTypeRules['shootoff.judged']!.permission,
        Permission.scoreCorrect);
    expect(eventTypeRules['target.reassigned']!.permission,
        Permission.drawManage);
    expect(eventTypeRules['stage.scoring_closed']!.permission,
        Permission.stageValidate);
    expect(eventTypeRules['stage.certified']!.permission,
        Permission.resultCertify);
    expect(eventTypeRules['quarantine.resolved']!.level,
        EventLevel.tournament);
    expect(eventTypeRules['score.voided']!.lock, LockClass.byTarget);
    expect(eventTypeRules['match.completed']!.lock, LockClass.matchUnits);
    expect(eventTypeRules['tie.resolved']!.lock, LockClass.stageExclusive);
  });

  test('quarantine filter uses reason_code like every other payload', () {
    final ok = validatePayload('quarantine.resolved', {
      'outcome': 'accept',
      'filter': {'reason_code': 'lease_expired'},
    });
    expect(ok, isEmpty);
    final old = validatePayload('quarantine.resolved', {
      'outcome': 'accept',
      'filter': {'reason': 'lease_expired'},
    });
    expect(old, isNotEmpty);
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd packages/core && dart test test/access/permissions_test.dart`
Expected: FAIL — `Undefined name 'Permission'`.

- [ ] **Step 3: Implement**

`packages/core/lib/src/access/permissions.dart`:

```dart
/// Права — фиксированный enum (§2.2). В БД — enum-тип `permission`
/// со значениями [wire].
enum Permission {
  tournamentConfigure('tournament.configure'),
  rulesApprove('rules.approve'),
  rulesReapprove('rules.reapprove'),
  staffManage('staff.manage'),
  entrySubmit('entry.submit'),
  entryApprove('entry.approve'),
  entryStatusChange('entry.status_change'),
  drawManage('draw.manage'),
  scoreWrite('score.write'),
  scoreCorrect('score.correct'),
  scoreEnterOnBehalf('score.enter_on_behalf'),
  confirmationRecord('confirmation.record'),
  tieResolve('tie.resolve'),
  stageStart('stage.start'),
  stageProtestWindow('stage.protest_window'),
  stageValidate('stage.validate'),
  resultCertify('result.certify'),
  certificationRevoke('certification.revoke'),
  resultPublish('result.publish'),
  bracketOverride('bracket.override'),
  protestFile('protest.file'),
  protestSign('protest.sign'),
  appealDecide('appeal.decide'),
  timerControl('timer.control'),
  broadcastControl('broadcast.control'),
  quarantineResolve('quarantine.resolve'),
  delegationRead('delegation.read'),
  protocolExport('protocol.export');

  const Permission(this.wire);
  final String wire;
}

/// Что блокирует триггер приёма (§2.8, дополнение §6.4).
enum LockClass {
  unit('unit'),
  matchUnits('match_units'),
  stageExclusive('stage_exclusive'),
  disciplineRow('discipline_row'),
  disciplineStages('discipline_stages'),
  quarantine('quarantine'),
  timer('timer'),

  /// Исправление: блокировка по уровню цели.
  byTarget('by_target');

  const LockClass(this.wire);
  final String wire;
}

/// Уровень события: к чему оно привязано в журнале.
enum EventLevel {
  unit('unit'),
  match('match'),
  stage('stage'),
  tournament('tournament'),
  byTarget('by_target');

  const EventLevel(this.wire);
  final String wire;
}

final class EventTypeRule {
  /// Основное право; null — только роль nysana_import (legacy).
  final Permission? permission;

  /// Альтернативное право (§2.2): ввод за другого, match.completed от
  /// главного судьи, исправление чужого или подтверждённого.
  final Permission? altPermission;
  final LockClass lock;
  final EventLevel level;

  const EventTypeRule(
    this.permission,
    this.lock,
    this.level, {
    this.altPermission,
  });
}

const _unit = EventLevel.unit;
const _stage = EventLevel.stage;

/// Таблица «тип события → право» (§2.2). Дополнительные условия
/// проверяет триггер приёма.
const Map<String, EventTypeRule> eventTypeRules = {
  'score.entered': EventTypeRule(
    Permission.scoreWrite,
    LockClass.unit,
    _unit,
    altPermission: Permission.scoreEnterOnBehalf,
  ),
  'score.submitted': EventTypeRule(
    Permission.scoreWrite,
    LockClass.unit,
    _unit,
    altPermission: Permission.scoreEnterOnBehalf,
  ),
  'score.corrected': EventTypeRule(
    Permission.scoreWrite,
    LockClass.byTarget,
    EventLevel.byTarget,
    altPermission: Permission.scoreCorrect,
  ),
  'score.voided': EventTypeRule(
    Permission.scoreWrite,
    LockClass.byTarget,
    EventLevel.byTarget,
    altPermission: Permission.scoreCorrect,
  ),
  'match.completed': EventTypeRule(
    Permission.scoreWrite,
    LockClass.matchUnits,
    EventLevel.match,
    altPermission: Permission.scoreCorrect,
  ),
  'shootoff.measured': EventTypeRule(
    Permission.scoreWrite,
    LockClass.matchUnits,
    EventLevel.match,
  ),
  'shootoff.judged': EventTypeRule(
    Permission.scoreCorrect,
    LockClass.matchUnits,
    EventLevel.match,
  ),
  'confirmation.recorded': EventTypeRule(
    Permission.confirmationRecord,
    LockClass.unit,
    _unit,
  ),
  'protest.filed': EventTypeRule(Permission.protestFile, LockClass.unit, _unit),
  'protest.decision_signed': EventTypeRule(
    Permission.protestSign,
    LockClass.unit,
    _unit,
  ),
  'appeal.filed': EventTypeRule(Permission.protestFile, LockClass.unit, _unit),
  'appeal.decided': EventTypeRule(
    Permission.appealDecide,
    LockClass.unit,
    _unit,
  ),
  'tie.resolved': EventTypeRule(
    Permission.tieResolve,
    LockClass.stageExclusive,
    _stage,
  ),
  'entry.status_changed': EventTypeRule(
    Permission.entryStatusChange,
    LockClass.stageExclusive,
    _stage,
  ),
  'target.reassigned': EventTypeRule(
    Permission.drawManage,
    LockClass.stageExclusive,
    _stage,
  ),
  'seed.swapped': EventTypeRule(
    Permission.bracketOverride,
    LockClass.stageExclusive,
    _stage,
  ),
  'bracket.override': EventTypeRule(
    Permission.bracketOverride,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.started': EventTypeRule(
    Permission.stageStart,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.scoring_closed': EventTypeRule(
    Permission.stageValidate,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.validated': EventTypeRule(
    Permission.stageValidate,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.certified': EventTypeRule(
    Permission.resultCertify,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.published': EventTypeRule(
    Permission.resultPublish,
    LockClass.stageExclusive,
    _stage,
  ),
  'certification.revoked': EventTypeRule(
    Permission.certificationRevoke,
    LockClass.stageExclusive,
    _stage,
  ),
  'stage.protest_window_changed': EventTypeRule(
    Permission.stageProtestWindow,
    LockClass.stageExclusive,
    _stage,
  ),
  'rules.approve': EventTypeRule(
    Permission.rulesApprove,
    LockClass.disciplineRow,
    EventLevel.tournament,
  ),
  'rules.reapproval_signed': EventTypeRule(
    Permission.rulesReapprove,
    LockClass.disciplineStages,
    EventLevel.tournament,
  ),
  'quarantine.resolved': EventTypeRule(
    Permission.quarantineResolve,
    LockClass.quarantine,
    EventLevel.tournament,
  ),
  'timer.started': EventTypeRule(
    Permission.timerControl,
    LockClass.timer,
    _stage,
  ),
  'timer.paused': EventTypeRule(
    Permission.timerControl,
    LockClass.timer,
    _stage,
  ),
  'timer.stopped': EventTypeRule(
    Permission.timerControl,
    LockClass.timer,
    _stage,
  ),
  'stage.legacy_certified': EventTypeRule(
    null,
    LockClass.stageExclusive,
    _stage,
  ),
  'match.legacy_result': EventTypeRule(
    null,
    LockClass.stageExclusive,
    _stage,
  ),
  'protest.legacy_decided': EventTypeRule(null, LockClass.unit, _unit),
};
```

В `packages/core/lib/nysana_core.dart` добавить строку после `export 'src/validate_event.dart';`:

```dart
export 'src/access/permissions.dart';
```

В `packages/core/lib/src/events/payloads.dart` в фильтре `quarantine.resolved` заменить `'reason': reasonCodeSpec,` на `'reason_code': reasonCodeSpec,`.

- [ ] **Step 4: Перегенерировать golden и прогнать всё ядро**

v1 ещё не выпущен и нигде не сохранён — версия схемы остаётся 1 (правило журнала подпроекта 1, Task 14).

Run: `cd packages/core && dart run tool/export_schemas.dart test/golden && dart format . && dart analyze --fatal-infos && dart test -p vm,chrome`
Expected: PASS; в `git diff test/golden` меняется только ключ `reason` → `reason_code` в `quarantine.resolved`.

- [ ] **Step 5: Commit**

```bash
git add packages/core
git commit -m "feat(core): permission enum, event type rules; quarantine filter uses reason_code

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
