import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana/features/training/drills.dart';

void main() {
  final json = File('assets/training/drills.json').readAsStringSync();

  test('the cards in the assets parse: 7 «Голова», 5 «Техника»', () {
    final drills = parseDrills(json);
    expect(drills.where((d) => d.kind == DrillKind.mind), hasLength(7));
    expect(drills.where((d) => d.kind == DrillKind.technique), hasLength(5));
  });

  test('every card has kk and ru, a source and its own id', () {
    final drills = parseDrills(json);
    expect({for (final d in drills) d.id}, hasLength(drills.length));
    for (final d in drills) {
      for (final lang in ['kk', 'ru']) {
        expect(d.title[lang], isNotEmpty, reason: '${d.id} title $lang');
        expect(d.steps[lang], isNotEmpty, reason: '${d.id} steps $lang');
      }
      expect(d.source, isNotEmpty, reason: d.id);
      expect(d.situations, isNotEmpty, reason: d.id);
      expect(d.level, inInclusiveRange(1, 3), reason: d.id);
    }
  });

  test('the reset and box breathing carry their breathing', () {
    final drills = {for (final d in parseDrills(json)) d.id: d};
    expect(drills['reset_30']!.breathing, [
      (phase: BreathPhase.inhale, seconds: 4),
      (phase: BreathPhase.hold, seconds: 4),
      (phase: BreathPhase.exhale, seconds: 6),
    ]);
    expect(drills['box_breathing']!.breathing, hasLength(4));
    expect(drills['pyramid']!.breathing, isNull);
    expect(drills['pyramid']!.blockPurpose, 'technique');
    expect(drills['reset_30']!.situations, contains(DrillSituation.trailing));
  });

  test('a broken card says which one', () {
    expect(() => parseDrills('not json'), throwsFormatException);
    expect(
      () => parseDrills(
        '{"drills": [{"id": "x1", "kind": "mind", "situations": [], '
        '"minutes": 1, "level": 1, "title": {"ru": "А"}, "steps": {}, '
        '"source": "s"}]}',
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('x1'),
        ),
      ),
    );
  });

  test('the text of a card in the app language, ru when it has none', () {
    final d = parseDrills(json).first;
    expect(d.titleIn('kk'), d.title['kk']);
    expect(d.titleIn('de'), d.title['ru']);
    expect(d.stepsIn('ru'), d.steps['ru']);
  });
}
