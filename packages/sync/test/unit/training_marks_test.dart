import 'package:nysana_sync/nysana_sync.dart';
import 'package:test/test.dart';

void main() {
  test('wire: points, a miss without a place, bad items, none', () {
    final m = marksFromWire([
      [120, -340],
      null,
      [2000, -9000.4],
      'x',
    ]);
    expect(m, [
      const ArrowMark(120, -340),
      null,
      const ArrowMark(markLimit, -markLimit),
      null,
    ]);
    expect(marksFromWire(null), isNull);
    expect(marksToWire([const ArrowMark(1, 2), null]), [
      [1, 2],
      null,
    ]);
    expect(marksToWire(const []), isNull);
    expect(marksToWire(null), isNull);
  });

  test('few marks: points and centre, no direction', () {
    final g = groupingOf([
      const ArrowMark(100, 100),
      null,
      const ArrowMark(300, 100),
    ]);
    expect(g.points, hasLength(2));
    expect(g.misses, 1);
    expect(g.centre, const ArrowMark(200, 100));
    expect(g.spread, 100);
    expect(g.enough, isFalse);
    expect(g.direction, isNull);
  });

  test('a group around the centre is «centre»', () {
    final g = groupingOf([
      for (var i = 0; i < 12; i++) ArrowMark(i.isEven ? 50 : -50, 20),
    ]);
    expect(g.direction, GroupingDirection.centre);
  });

  test('eight directions', () {
    GroupingDirection? dir(int x, int y) => groupingOf([
      for (var i = 0; i < groupingMinMarks; i++) ArrowMark(x, y),
    ]).direction;
    expect(dir(0, 400), GroupingDirection.up);
    expect(dir(400, 400), GroupingDirection.upRight);
    expect(dir(400, 0), GroupingDirection.right);
    expect(dir(400, -400), GroupingDirection.downRight);
    expect(dir(0, -400), GroupingDirection.down);
    expect(dir(-400, -400), GroupingDirection.downLeft);
    expect(dir(-400, 0), GroupingDirection.left);
    expect(dir(-400, 400), GroupingDirection.upLeft);
  });

  test('only the latest marks count', () {
    final g = groupingOf([
      for (var i = 0; i < groupingMaxMarks; i++) const ArrowMark(-500, 0),
      for (var i = 0; i < groupingMaxMarks; i++) const ArrowMark(500, 0),
    ]);
    expect(g.points, hasLength(groupingMaxMarks));
    expect(g.direction, GroupingDirection.right);
  });
}
