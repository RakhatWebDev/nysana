import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('permission wire names are exactly the spec §2.2 list', () {
    expect(Permission.values.map((p) => p.wire).toList(), [
      'tournament.configure',
      'rules.approve',
      'rules.reapprove',
      'staff.manage',
      'entry.submit',
      'entry.approve',
      'entry.status_change',
      'draw.manage',
      'score.write',
      'score.correct',
      'score.enter_on_behalf',
      'confirmation.record',
      'tie.resolve',
      'stage.start',
      'stage.protest_window',
      'stage.validate',
      'result.certify',
      'certification.revoke',
      'result.publish',
      'bracket.override',
      'protest.file',
      'protest.sign',
      'appeal.decide',
      'timer.control',
      'broadcast.control',
      'quarantine.resolve',
      'delegation.read',
      'protocol.export',
    ]);
  });

  test('every catalog type has exactly one rule', () {
    expect(eventTypeRules.keys.toSet(), eventCatalog.keys.toSet());
  });

  test('legacy-only types need no permission, all others need one', () {
    for (final e in eventCatalog.entries) {
      final rule = eventTypeRules[e.key]!;
      expect(rule.permission == null, e.value.legacyOnly, reason: e.key);
    }
  });

  test('spec §2.2 table rows', () {
    expect(eventTypeRules['score.entered']!.permission, Permission.scoreWrite);
    expect(
      eventTypeRules['score.entered']!.altPermission,
      Permission.scoreEnterOnBehalf,
    );
    expect(
      eventTypeRules['match.completed']!.altPermission,
      Permission.scoreCorrect,
    );
    expect(
      eventTypeRules['shootoff.judged']!.permission,
      Permission.scoreCorrect,
    );
    expect(
      eventTypeRules['target.reassigned']!.permission,
      Permission.drawManage,
    );
    expect(
      eventTypeRules['stage.scoring_closed']!.permission,
      Permission.stageValidate,
    );
    expect(
      eventTypeRules['stage.certified']!.permission,
      Permission.resultCertify,
    );
    expect(eventTypeRules['quarantine.resolved']!.level, EventLevel.tournament);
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
