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
    final matches = (e['matches']! as List).cast<Map<String, Object?>>();
    expect(matches, isNotEmpty);
    for (final m in matches) {
      final status = (m['result']! as Map<String, Object?>)['status'];
      expect(status, anyOf('decided', 'void'), reason: '${m['slot']}');
    }
  });

  test('digests on this platform equal the VM golden', () {
    expect(outputs.keys.toSet(), goldenDigests.keys.toSet());
    for (final entry in outputs.entries) {
      expect(
        digestOf(entry.value),
        goldenDigests[entry.key],
        reason: entry.key,
      );
    }
  });
}
