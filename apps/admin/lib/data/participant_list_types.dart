// Participant lists as the operator functions of migration
// 20261210000200_participant_lists.sql return them.

import 'package:flutter/foundation.dart';

import 'operator_types.dart';

/// The paper consent to publish the name, as the list shows it.
enum ListConsent {
  granted,
  refused,
  unknown;

  static ListConsent parse(Object? value) => switch (value) {
    'granted' => granted,
    'refused' => refused,
    _ => unknown,
  };
}

/// A stored list in the overview.
@immutable
class ParticipantListSummary {
  const ParticipantListSummary({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.rows,
    required this.claimed,
  });

  factory ParticipantListSummary.fromJson(Map<String, dynamic> json) =>
      ParticipantListSummary(
        id: json['id'] as String,
        title: json['title'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        rows: (json['rows'] as num).toInt(),
        claimed: (json['claimed'] as num).toInt(),
      );

  final String id;
  final String title;
  final DateTime createdAt;
  final int rows;

  /// How many of its people have signed in and taken their profile.
  final int claimed;
}

/// A person of a stored list.
@immutable
class ParticipantRow {
  const ParticipantRow({
    required this.rowNo,
    required this.created,
    required this.person,
    this.birthYear,
    this.region,
    this.team,
    this.consent = ListConsent.unknown,
    this.claimCode,
    this.claimed = false,
    this.managed = false,
  });

  factory ParticipantRow.fromJson(Map<String, dynamic> json) => ParticipantRow(
    rowNo: (json['row_no'] as num).toInt(),
    created: json['outcome'] == 'created',
    person: PersonBrief.fromJson(json['person'] as Map<String, dynamic>),
    birthYear: (json['birth_year'] as num?)?.toInt(),
    region: json['region'] as String?,
    team: json['team'] as String?,
    consent: ListConsent.parse(json['consent']),
    claimCode: json['claim_code'] as String?,
    claimed: json['claimed'] as bool? ?? false,
    managed: json['managed'] as bool? ?? false,
  );

  /// The row number in the organizer's file.
  final int rowNo;

  /// A new registry record (else an existing one was linked).
  final bool created;
  final PersonBrief person;
  final int? birthYear;
  final String? region;
  final String? team;
  final ListConsent consent;

  /// `ABCDE-FGHJK`; null once the profile is taken (or for a profile that
  /// already had an account).
  final String? claimCode;

  /// An account holds the profile.
  final bool claimed;

  /// A parent or coach manages it (a child taken by the code).
  final bool managed;
}

@immutable
class ParticipantList {
  const ParticipantList({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.rows,
  });

  factory ParticipantList.fromJson(Map<String, dynamic> json) =>
      ParticipantList(
        id: json['id'] as String,
        title: json['title'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
        rows: [
          for (final r in json['rows'] as List<dynamic>)
            ParticipantRow.fromJson(r as Map<String, dynamic>),
        ],
      );

  final String id;
  final String title;
  final DateTime createdAt;
  final List<ParticipantRow> rows;
}

/// A registry record that looks like a row of the file.
@immutable
class MatchCandidate {
  const MatchCandidate({required this.person, required this.yearMatch});

  factory MatchCandidate.fromJson(Map<String, dynamic> json) => MatchCandidate(
    person: PersonBrief.fromJson(json),
    yearMatch: json['year_match'] as bool? ?? false,
  );

  final PersonBrief person;

  /// Same birth year as the row.
  final bool yearMatch;
}

/// `operator_match_participants`: row number → its candidates.
Map<int, List<MatchCandidate>> parseMatches(List<dynamic> json) => {
  for (final r in json.cast<Map<String, dynamic>>())
    (r['row_no'] as num).toInt(): [
      for (final c in r['candidates'] as List<dynamic>)
        MatchCandidate.fromJson(c as Map<String, dynamic>),
    ],
};
