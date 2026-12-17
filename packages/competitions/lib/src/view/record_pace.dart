import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/records.dart';

/// A qualification on its way to a country record (T47), or past it.
sealed class RecordPace {
  const RecordPace({required this.record});

  /// The country record now.
  final int record;
}

/// Half the ends or more shot, the pace holds the record and it can still
/// be beaten: «Идёт на рекорд: нужно [need] из [left]».
final class RecordChase extends RecordPace {
  const RecordChase({
    required super.record,
    required this.need,
    required this.left,
  });

  /// Points still needed to beat the record (record + 1 − total).
  final int need;

  /// The most the ends left can give.
  final int left;

  @override
  bool operator ==(Object other) =>
      other is RecordChase &&
      other.record == record &&
      other.need == need &&
      other.left == left;

  @override
  int get hashCode => Object.hash(record, need, left);
}

/// The total is above the record: «Новый рекорд». Official once the
/// protocol of a major tournament is signed.
final class RecordBeaten extends RecordPace {
  const RecordBeaten({required super.record});

  @override
  bool operator ==(Object other) =>
      other is RecordBeaten && other.record == record;

  @override
  int get hashCode => record.hashCode;
}

/// The pace of one qualification: [total] after [endsShot] of [ends] ends
/// of [arrows] arrows worth up to [arrowMax], against [record]. Null when
/// there is nothing to show: fewer than half the ends, the record out of
/// reach, behind the pace, or finished without beating it.
@visibleForTesting
RecordPace? recordPace({
  required int total,
  required int endsShot,
  required int ends,
  required int arrows,
  required int arrowMax,
  required int record,
}) {
  if (endsShot <= 0 || ends <= 0) return null;
  if (total > record) return RecordBeaten(record: record);
  if (endsShot >= ends || endsShot * 2 < ends) return null;
  final left = (ends - endsShot) * arrows * arrowMax;
  if (total + left <= record) return null;
  // On pace: the average so far, kept up, reaches the record.
  if (total * ends < record * endsShot) return null;
  return RecordChase(record: record, need: record + 1 - total, left: left);
}

/// The record category of a programme: its discipline key is a category
/// key and its qualification is the standard round of that category
/// (same best total). Null otherwise.
RecordCategory? recordCategoryOf(
  Program program,
  ProgramFormat? format,
  CountryRecords records,
) {
  final max = format?.qualMax;
  if (max == null) return null;
  for (final c in records.categories) {
    if (c.key == program.disciplineKey && c.max == max) return c;
  }
  return null;
}

/// The record pace of every entry in a programme's qualification, by entry
/// id, while the qualification is open. Empty when the programme has no
/// record category, no men's/women's
/// category, no country record yet or no progress from the server.
Map<String, RecordPace> recordPaces(
  TournamentData data,
  String competitionId,
  CountryRecords records,
) {
  final program = data.programs
      .where((p) => p.competitionId == competitionId)
      .firstOrNull;
  if (program == null || program.isTeam) return const {};
  final sex = switch (program.sex) {
    'm' => RecordSex.m,
    'f' => RecordSex.f,
    _ => null,
  };
  final format = data.formats[competitionId];
  final category = recordCategoryOf(program, format, records);
  if (sex == null || category == null || format == null) return const {};
  final record = records.recordOf(category.key, sex);
  final stage = data.stageOf(competitionId, StageKind.qualification);
  // Only while the qualification is shot: a signed protocol of a major
  // tournament is in the records already, another one never counted.
  if (record == null ||
      stage == null ||
      stage.lifecycle == 'certified' ||
      stage.lifecycle == 'published') {
    return const {};
  }
  return {
    for (final s in data.standings)
      if (s.stageId == stage.id && s.total != null)
        s.entryId: ?recordPace(
          total: s.total!,
          endsShot: data.endsShot[s.entryId] ?? 0,
          ends: format.qualEnds!,
          arrows: format.qualArrows!,
          arrowMax: format.arrowMax!,
          record: record.total,
        ),
  };
}
