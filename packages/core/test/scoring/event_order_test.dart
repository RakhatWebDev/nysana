import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

import '../support/event_builder.dart';

void main() {
  test(
    'stage event k goes after unit events that saw k-1 and before those that saw k',
    () {
      final b = EventBuilder();
      final e1 = b.endArrows('a', 1, [1]); // seen 0
      final s1 = b.statusChanged('a', 'dns'); // stage 1
      final e2 = b.endArrows('b', 1, [1]); // seen 1
      final e3 = b.endArrows('a', 2, [0]); // seen 1
      final ordered = orderEvents([e3, s1, e2, e1]);
      expect(
        ordered.map((e) => e.eventId),
        [e1, s1, e3, e2].map((e) => e.eventId),
      );
    },
  );

  test('events of one unit keep unit_event_no order; duplicates dropped', () {
    final b = EventBuilder();
    final x1 = b.endArrows('a', 1, [1]);
    final x2 = b.endArrows('a', 1, [0]);
    final ordered = orderEvents([x2, x1, x2]);
    expect(ordered.map((e) => e.eventId), [x1.eventId, x2.eventId]);
  });
}
