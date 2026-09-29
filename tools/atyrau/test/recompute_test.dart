import 'package:atyrau/src/cli.dart';
import 'package:atyrau/src/recompute.dart';
import 'package:test/test.dart';

void main() {
  Future<(int, String)> go(
    RecomputeArgs a, {
    List<String> others = const [],
    List<String>? asked,
  }) async {
    final err = StringBuffer();
    final code = await recomputeGuarded(
      a,
      StringBuffer(),
      err,
      others: (db) async {
        asked?.add(db);
        return others;
      },
    );
    return (code, '$err');
  }

  test('a local database only, even with --force', () async {
    final asked = <String>[];
    final (code, err) = await go(
      const RecomputeArgs(
        dbUrl: 'postgres://u:p@db.example.com/x',
        force: true,
      ),
      asked: asked,
    );
    expect(code, ExitCodes.error);
    expect(err, contains('is not a local database'));
    expect(asked, isEmpty);
    expect(isLocalDb(defaultDbUrl), isTrue);
    expect(isLocalDb('postgres://u:p@localhost:5432/x'), isTrue);
  });

  test(
    'refuses tournaments that are not import ones, unless --force',
    () async {
      final (code, err) = await go(
        const RecomputeArgs(dbUrl: defaultDbUrl),
        others: ['club-cup', 'it-x'],
      );
      expect(code, ExitCodes.error);
      expect(err, contains('2 tournament(s) that are not import ones'));
      expect(err, contains('club-cup'));
    },
  );

  test('--force is a flag of the command (default off)', () {
    final r = buildCommands().firstWhere((c) => c.name == 'recompute');
    final a = r.parse(['--db', defaultDbUrl, '--force']) as RecomputeArgs;
    expect(a.force, isTrue);
    expect((r.parse(['--db', defaultDbUrl]) as RecomputeArgs).force, isFalse);
  });
}
