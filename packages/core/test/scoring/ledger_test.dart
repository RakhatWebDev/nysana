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
      b.unit(
        'score.entered',
        'u:end:a:1',
        {
          'subject': endSubject('a', 1),
          'value': arrows([0, 0, 0]),
        },
        author: 'head-1',
        onBehalfOf: 'judge-1',
        source: 'paper',
      ),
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
    final l = ledgerOf([
      entered,
      submit,
      b.voidEvent(submit),
      b.voidEvent(entered),
    ]);
    expect(l[key]!.submitted, isFalse);
    expect(l[key]!.value, isNull);
  });

  test('invalid values are kept but not counted; orphans are reported', () {
    final b = EventBuilder();
    final bogus = b.endArrows('zzz', 9, [1]);
    final a1 = b.endArrows('a', 1, [2, 1, 1]);
    final a2 = b.endArrows('a', 2, [1, 1, 1, 1]);
    final orphan = b.correct(bogus, total(1)); // bogus не в журнале → orphan
    final l = ledgerOf([a1, a2, orphan]);
    expect(l[key]!.invalid, isTrue);
    expect(l[key]!.value, isNull);
    expect(l[key]!.candidates.single.invalidReason, 'arrow_value_not_allowed');
    expect(l['end:a:2']!.candidates.single.invalidReason, 'too_many_arrows');
    expect(l.orphanEventIds, [orphan.eventId]);
  });

  test('void of a void resolves its target and changes nothing', () {
    final b = EventBuilder();
    final entered = b.endArrows('a', 1, [1, 1, 1]);
    final v1 = b.voidEvent(entered);
    final l = ledgerOf([entered, v1, b.voidEvent(v1)]);
    expect(l.orphanEventIds, isEmpty);
    expect(l[key]!.value, isNull);
  });

  test('correction of a void replaces the subject value', () {
    final b = EventBuilder();
    final entered = b.endArrows('a', 1, [1, 1, 1]);
    final v1 = b.voidEvent(entered);
    final l = ledgerOf([entered, v1, b.correct(v1, total(2))]);
    expect(l.orphanEventIds, isEmpty);
    expect(l[key]!.value!.total, 2);
  });

  test('voiding an orphan clears it and the void is not an orphan', () {
    final b = EventBuilder();
    final lost = b.endArrows('a', 1, [1, 0, 0]); // в журнал не попал
    final orphan = b.correct(lost, arrows([1, 1, 0]));
    expect(ledgerOf([orphan]).orphanEventIds, [orphan.eventId]);
    final v1 = b.voidEvent(orphan);
    expect(ledgerOf([orphan, v1]).orphanEventIds, isEmpty);
    // Void of that void — no-op, как и любой void-of-void.
    expect(ledgerOf([orphan, v1, b.voidEvent(v1)]).orphanEventIds, isEmpty);
  });

  test(
    'two voids of the same orphan: the second is a no-op, not an orphan',
    () {
      final b = EventBuilder();
      final lost = b.endArrows('a', 1, [1, 0, 0]); // в журнал не попал
      final orphan = b.correct(lost, arrows([1, 1, 0]));
      final l = ledgerOf([orphan, b.voidEvent(orphan), b.voidEvent(orphan)]);
      expect(l.orphanEventIds, isEmpty);
    },
  );

  test('round subjects remember which entry the scores were entered for', () {
    final b = EventBuilder();
    final l = ledgerOf([
      b.roundArrows('m1', 1, 2, 'e7', [1, 0, 1]),
    ]);
    expect(l['round:m1:1:2']!.entryIds, {'e7'});
  });
}
