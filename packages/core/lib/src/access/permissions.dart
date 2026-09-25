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
  'match.legacy_result': EventTypeRule(null, LockClass.stageExclusive, _stage),
  'protest.legacy_decided': EventTypeRule(null, LockClass.unit, _unit),
};
