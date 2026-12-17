import 'package:nysana_admin/data/open_round_repository.dart';

/// In memory: seasons and the week's attempts.
final class FakeOpenRoundAdminRepository implements OpenRoundAdminRepository {
  FakeOpenRoundAdminRepository({
    List<OpenRoundSeasonRow> seasons = const [],
    this.attempts = const [],
  }) : _seasons = [...seasons];

  final List<OpenRoundSeasonRow> _seasons;
  List<OpenRoundAttempt> attempts;
  final excluded = <(String, String), String>{};
  var _n = 0;

  @override
  Future<List<OpenRoundSeasonRow>> seasons() async => [..._seasons];

  @override
  Future<String> saveSeason({
    required String name,
    required DateTime startsOn,
    required DateTime endsOn,
    required int bestWeeks,
    String? id,
  }) async {
    if (!endsOn.isAfter(startsOn)) {
      throw const OpenRoundAdminError('season_invalid');
    }
    for (final s in _seasons) {
      if (s.id != id &&
          !s.startsOn.isAfter(endsOn) &&
          !startsOn.isAfter(s.endsOn)) {
        throw const OpenRoundAdminError('season_overlap');
      }
    }
    final row = OpenRoundSeasonRow(
      id: id ?? 's${++_n}',
      name: name,
      startsOn: startsOn,
      endsOn: endsOn,
      bestWeeks: bestWeeks,
    );
    _seasons
      ..removeWhere((s) => s.id == row.id)
      ..add(row);
    return row.id;
  }

  @override
  Future<void> deleteSeason(String id) async =>
      _seasons.removeWhere((s) => s.id == id);

  @override
  Future<(DateTime, List<OpenRoundAttempt>)> week([DateTime? week]) async => (
    week ?? DateTime.utc(2026, 12, 14),
    [
      for (final a in attempts)
        if (excluded[(a.compId, a.userId)] case final reason?)
          OpenRoundAttempt(
            compId: a.compId,
            userId: a.userId,
            hits: a.hits,
            attempt: a.attempt,
            counted: false,
            name: a.name,
            club: a.club,
            sex: a.sex,
            reason: 'excluded',
            exclusionReason: reason,
          )
        else
          a,
    ],
  );

  @override
  Future<void> exclude(
    String compId,
    String userId, {
    required bool excluded,
    String? reason,
  }) async {
    if (excluded) {
      this.excluded[(compId, userId)] = reason!;
    } else {
      this.excluded.remove((compId, userId));
    }
  }
}
