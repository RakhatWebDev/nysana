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

  test(
    'every type has a valid, an extra-field and (if non-empty) a wrong-type case',
    () {
      final names = conformanceCases().map((c) => c.name).toSet();
      for (final t in eventCatalog.keys) {
        expect(names, contains('$t valid'));
        expect(names, contains('$t extra field'));
      }
    },
  );

  test('valid cases are accepted by the core, except features after v1', () {
    for (final c in conformanceCases().where(
      (c) => c.name.endsWith(' valid'),
    )) {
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

  test('expected reasons cover every core code', () {
    expect({
      for (final c in conformanceCases()) ...c.expected,
    }, coreReasonCodes.toSet());
  });

  test('cross-cutting cases', () {
    final byName = {for (final c in conformanceCases()) c.name: c};
    expect(byName['unknown type']!.expected, ['unknown_type']);
    expect(byName['score.voided without supersedes']!.expected, [
      'supersedes_required',
    ]);
    expect(byName['match.completed with supersedes']!.expected, [
      'supersedes_not_allowed',
    ]);
    expect(byName['paper without on_behalf']!.expected, [
      'paper_requires_on_behalf_of',
    ]);
    expect(byName['paper without reason']!.expected, ['paper_requires_reason']);
    expect(byName['on_behalf from device']!.expected, [
      'on_behalf_requires_paper',
    ]);
    expect(byName['paper entry valid']!.expected, isEmpty);
    expect(byName['stage.validated from legacy import']!.expected, [
      'not_allowed_for_legacy_import',
    ]);
    expect(byName['tie.resolved draw from legacy import']!.expected, [
      'draw_not_allowed_for_legacy_import',
    ]);
    expect(byName['match.legacy_result from device']!.expected, [
      'legacy_only',
    ]);
    expect(
      byName['legacy without client_recorded_at with supersedes']!.expected,
      ['supersedes_not_allowed'],
    );
    expect(
      byName['legacy without client_recorded_at with on_behalf']!.expected,
      ['on_behalf_requires_paper'],
    );
    expect(byName['appeal.filed valid']!.expected, ['not_enabled_in_v1']);
  });
}
