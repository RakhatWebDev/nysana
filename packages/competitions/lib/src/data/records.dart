import 'package:flutter/foundation.dart';

import 'models.dart';

/// A record category (`nysana_private.record_category`): a catalogue target
/// with its standard round. [key] is the training target key (`jamby`,
/// `qalqan`, `qalqan_tr`, `puta`, `orta_asia`).
@immutable
final class RecordCategory {
  const RecordCategory({
    required this.key,
    required this.name,
    required this.max,
    this.distanceM,
  });

  factory RecordCategory.fromJson(Map<String, Object?> j) => RecordCategory(
    key: j['key']! as String,
    name: LocalizedText.fromJson(j['name']),
    max: (j['max']! as num).toInt(),
    distanceM: (j['distance_m'] as num?)?.toDouble(),
  );

  final String key;
  final LocalizedText name;

  /// The most a standard round gives (25, 63, 126, 315).
  final int max;
  final double? distanceM;
}

/// Men's or women's record.
enum RecordSex {
  m,
  f;

  static RecordSex parse(Object? raw) => raw == 'f' ? f : m;
}

/// How a result entered a record's history.
enum RecordKind {
  /// A new record.
  set,

  /// The record equalled: another holder beside the first.
  equal;

  static RecordKind parse(Object? raw) => raw == 'equal' ? equal : set;
}

/// One line of a country record: a holder or a history line.
@immutable
final class RecordLine {
  const RecordLine({
    required this.total,
    required this.onDate,
    required this.kind,
    required this.display,
    required this.tournamentSlug,
    required this.tournamentName,
    this.until,
    this.nysanaNo,
  });

  factory RecordLine.fromJson(Map<String, Object?> j) => RecordLine(
    total: (j['total']! as num).toInt(),
    onDate: DateTime.parse(j['on_date']! as String),
    until: switch (j['until']) {
      final String s => DateTime.parse(s),
      _ => null,
    },
    kind: RecordKind.parse(j['kind']),
    display: EntryDisplay.fromJson(j['display']),
    nysanaNo: (j['nysana_no'] as num?)?.toInt(),
    tournamentSlug: j['tournament_slug']! as String,
    tournamentName: LocalizedText.fromJson(j['tournament_name']),
  );

  final int total;
  final DateTime onDate;

  /// When a better result came; null — still standing.
  final DateTime? until;
  final RecordKind kind;

  /// The name as in the tournament's table.
  final EntryDisplay display;

  /// The person's public page, when it is open.
  final int? nysanaNo;
  final String tournamentSlug;
  final LocalizedText tournamentName;

  /// Days the record stood (to [today] while it still stands).
  int daysHeld(DateTime today) {
    final end = until ?? DateTime(today.year, today.month, today.day);
    final d = end.difference(onDate).inDays;
    return d < 0 ? 0 : d;
  }
}

/// The record of one category for men or women.
@immutable
final class CountryRecord {
  const CountryRecord({
    required this.category,
    required this.sex,
    required this.total,
    required this.holders,
    required this.history,
  });

  factory CountryRecord.fromJson(Map<String, Object?> j) => CountryRecord(
    category: j['category']! as String,
    sex: RecordSex.parse(j['sex']),
    total: (j['total']! as num).toInt(),
    holders: _lines(j['holders']),
    history: _lines(j['history']),
  );

  final String category;
  final RecordSex sex;
  final int total;

  /// The first holder first.
  final List<RecordLine> holders;

  /// Newest first.
  final List<RecordLine> history;
}

List<RecordLine> _lines(Object? raw) => [
  if (raw is List)
    for (final r in raw)
      RecordLine.fromJson((r as Map).cast<String, Object?>()),
];

/// Country records (`public_country_records`): every category, and the
/// records that exist.
@immutable
final class CountryRecords {
  const CountryRecords({required this.categories, required this.records});

  factory CountryRecords.fromJson(Object? json) {
    final j = json is Map ? json.cast<String, Object?>() : <String, Object?>{};
    return CountryRecords(
      categories: [
        if (j['categories'] case final List<Object?> l)
          for (final c in l)
            RecordCategory.fromJson((c! as Map).cast<String, Object?>()),
      ],
      records: [
        if (j['records'] case final List<Object?> l)
          for (final r in l)
            CountryRecord.fromJson((r! as Map).cast<String, Object?>()),
      ],
    );
  }

  static const empty = CountryRecords(categories: [], records: []);

  final List<RecordCategory> categories;
  final List<CountryRecord> records;

  CountryRecord? recordOf(String category, RecordSex sex) {
    for (final r in records) {
      if (r.category == category && r.sex == sex) return r;
    }
    return null;
  }
}

/// A country record a person holds now (`person_record_titles`,
/// `public_person_record_titles`).
@immutable
final class RecordTitle {
  const RecordTitle({
    required this.categoryKey,
    required this.categoryName,
    required this.sex,
    required this.total,
    required this.max,
    required this.onDate,
    required this.tournamentSlug,
    required this.tournamentName,
  });

  factory RecordTitle.fromJson(Map<String, Object?> j) => RecordTitle(
    categoryKey: j['category_key']! as String,
    categoryName: LocalizedText.fromJson(j['category_name']),
    sex: RecordSex.parse(j['sex']),
    total: (j['total']! as num).toInt(),
    max: (j['max']! as num).toInt(),
    onDate: DateTime.parse(j['on_date']! as String),
    tournamentSlug: j['tournament_slug']! as String,
    tournamentName: LocalizedText.fromJson(j['tournament_name']),
  );

  final String categoryKey;
  final LocalizedText categoryName;
  final RecordSex sex;
  final int total;
  final int max;
  final DateTime onDate;
  final String tournamentSlug;
  final LocalizedText tournamentName;
}

/// A person's best official qualification in a category, in any public
/// tournament (`person_official_bests`).
@immutable
final class OfficialBest {
  const OfficialBest({
    required this.categoryKey,
    required this.total,
    required this.max,
    required this.onDate,
    required this.tournamentSlug,
    required this.tournamentName,
  });

  factory OfficialBest.fromJson(Map<String, Object?> j) => OfficialBest(
    categoryKey: j['category_key']! as String,
    total: (j['total']! as num).toInt(),
    max: (j['max']! as num).toInt(),
    onDate: DateTime.parse(j['on_date']! as String),
    tournamentSlug: j['tournament_slug']! as String,
    tournamentName: LocalizedText.fromJson(j['tournament_name']),
  );

  final String categoryKey;
  final int total;
  final int max;
  final DateTime onDate;
  final String tournamentSlug;
  final LocalizedText tournamentName;
}

/// An entry of a tournament whose person holds a country record now
/// (`public_tournament_record_holders`).
@immutable
final class RecordHolderEntry {
  const RecordHolderEntry({
    required this.entryId,
    required this.categoryKey,
    required this.total,
    required this.max,
  });

  factory RecordHolderEntry.fromJson(Map<String, Object?> j) =>
      RecordHolderEntry(
        entryId: j['entry_id']! as String,
        categoryKey: j['category_key']! as String,
        total: (j['total']! as num).toInt(),
        max: (j['max']! as num).toInt(),
      );

  final String entryId;
  final String categoryKey;
  final int total;
  final int max;
}

/// Where a beaten record was held (`my_records_beaten`).
enum BeatenRecordScope { country, club }

/// A record the signed-in person held and someone else beat in a given
/// window (`my_records_beaten`): the best they held in that category and
/// sex. Beating one's own record or equalling it is not here.
@immutable
final class BeatenRecord {
  const BeatenRecord({
    required this.scope,
    required this.categoryKey,
    required this.categoryName,
    required this.sex,
    required this.total,
    required this.beatenBy,
    required this.max,
    required this.beatenAt,
    this.clubId,
    this.clubName,
  });

  factory BeatenRecord.fromJson(Map<String, Object?> j) => BeatenRecord(
    scope: j['scope'] == 'club'
        ? BeatenRecordScope.club
        : BeatenRecordScope.country,
    clubId: j['club_id'] as String?,
    clubName: j['club_name'] as String?,
    categoryKey: j['category_key']! as String,
    categoryName: LocalizedText.fromJson(j['category_name']),
    sex: RecordSex.parse(j['sex']),
    total: (j['total']! as num).toInt(),
    beatenBy: (j['beaten_by']! as num).toInt(),
    max: (j['max']! as num).toInt(),
    beatenAt: DateTime.parse(j['beaten_at']! as String),
  );

  final BeatenRecordScope scope;

  /// The club, for a club record.
  final String? clubId;
  final String? clubName;
  final String categoryKey;
  final LocalizedText categoryName;
  final RecordSex sex;

  /// The record the person held.
  final int total;

  /// The result that beat it.
  final int beatenBy;
  final int max;
  final DateTime beatenAt;
}
