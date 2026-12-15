import 'package:nysana_core/nysana_core.dart';
import 'package:test/test.dart';

void main() {
  test('league presets parse: Jamby 5×5, Qalqan 7×9, points 3/1/0', () {
    final sizes = <String, (int, int)>{};
    for (final p in leaguePresetDrafts) {
      final r = parseDisciplineParams(p.params);
      expect(r, isA<ParamsOk<DisciplineParams>>(), reason: p.key);
      final l = (r as ParamsOk<DisciplineParams>).value.league!;
      expect((l.points.win, l.points.draw, l.points.loss), (3, 1, 0));
      sizes[p.key] = (l.match.ends, l.match.arrowsPerEnd);
      expect(isLeaguePreset(p.params), isTrue);
    }
    expect(sizes, {'jamby_league': (5, 5), 'qalqan_league': (7, 9)});
    for (final p in altynOrdaPresetDrafts) {
      expect(isLeaguePreset(p.params), isFalse);
    }
  });
}
