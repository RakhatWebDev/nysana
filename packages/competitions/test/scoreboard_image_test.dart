import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';

void main() {
  final ru = lookupNysanaCompetitionsLocalizations(const Locale('ru'));
  final data = sampleTournament(finished: true);
  BracketMatch match(String id) => data.matches.firstWhere((m) => m.id == id);

  test('the last plate is the match itself: totals, winner, seeds', () {
    final m = match('m-sf1');
    final p = scoreboardPlateFor(ru, data, m, roundsShot(m), 'ru');
    expect(p.header, contains('Полуфинал'));
    expect(p.side1.rounds, [5, 5, 4]);
    expect(p.side1.total, 14);
    expect(p.side2.total, 12);
    expect(p.side1.winner, isTrue);
    expect(p.side2.winner, isFalse);
    expect(p.side1.seed, isNotNull);
    expect(p.footer, isNull);
  });

  test('a plate after round N shows the rounds so far and no winner', () {
    final m = match('m-sf1');
    final p = scoreboardPlateFor(ru, data, m, 2, 'ru');
    expect(p.side1.rounds, [5, 5]);
    expect(p.side1.total, 10);
    expect(p.side2.total, 8);
    expect(p.side1.winner, isFalse);
    final before = scoreboardPlateFor(ru, data, m, 0, 'ru');
    expect(before.side1.total, isNull);
  });

  test('a shoot-off win is said on the last plate only', () {
    final m = match('m-sf2');
    expect(
      scoreboardPlateFor(ru, data, m, 3, 'ru').footer,
      'Победа в перестрелке',
    );
    expect(scoreboardPlateFor(ru, data, m, 2, 'ru').footer, isNull);
  });

  testWidgets('the picture is a transparent 1920×1080 PNG', (tester) async {
    final m = match('m-f');
    final bytes = await tester.runAsync(
      () => renderScoreboardImage(scoreboardPlateFor(ru, data, m, 3, 'ru')),
    );
    expect(bytes!.sublist(1, 4), [0x50, 0x4E, 0x47]);
    int be(int o) =>
        (bytes[o] << 24) |
        (bytes[o + 1] << 16) |
        (bytes[o + 2] << 8) |
        bytes[o + 3];
    expect(be(16), 1920);
    expect(be(20), 1080);
    // Colour type 6: RGBA, so the background can be transparent.
    expect(bytes[25], 6);
  });
}
