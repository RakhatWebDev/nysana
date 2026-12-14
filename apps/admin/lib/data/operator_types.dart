// What the operator console reads: profile requests, people and their
// managers, parsed from the operator_* functions (migration
// 20261209000200_operator_console.sql). Parsing is strict about the fields
// the screens rely on and lenient about the rest.

import 'package:flutter/foundation.dart';

/// `profile_request.status`.
enum RequestStatus {
  pending('pending'),
  approved('approved'),
  rejected('rejected');

  const RequestStatus(this.wire);

  final String wire;

  static RequestStatus parse(Object? value) => switch (value) {
    'pending' => pending,
    'approved' => approved,
    'rejected' => rejected,
    _ => throw FormatException('unknown request status: $value'),
  };
}

/// `profile_request.kind`. Stage 1 creates only [claimProfile]; the other two
/// are listed so that a row made by hand still shows.
enum RequestKind {
  claimProfile('claim_profile'),
  merge('merge'),
  numberDispute('number_dispute');

  const RequestKind(this.wire);

  final String wire;

  static RequestKind parse(Object? value) => switch (value) {
    'claim_profile' => claimProfile,
    'merge' => merge,
    'number_dispute' => numberDispute,
    _ => throw FormatException('unknown request kind: $value'),
  };
}

/// `person_manager.relation`.
enum ManagerRelation {
  creator('creator'),
  parent('parent'),
  coach('coach'),
  organizer('organizer');

  const ManagerRelation(this.wire);

  final String wire;

  /// Unknown values read as [creator]: the row is still shown.
  static ManagerRelation parse(Object? value) => switch (value) {
    'parent' => parent,
    'coach' => coach,
    'organizer' => organizer,
    _ => creator,
  };
}

/// A person in a list: number, name, year, flags.
@immutable
class PersonBrief {
  const PersonBrief({
    required this.id,
    required this.nysanaNo,
    required this.displayName,
    this.latinName,
    this.birthYear,
    this.country,
    this.isMinor = false,
    this.mergedInto,
    this.anonymized = false,
    this.owned = false,
  });

  factory PersonBrief.fromJson(Map<String, dynamic> json) => PersonBrief(
    id: json['id'] as String,
    nysanaNo: json['nysana_no'] as String,
    displayName: (json['display_name'] as String?) ?? '',
    latinName: json['latin_name'] as String?,
    birthYear: (json['birth_year'] as num?)?.toInt(),
    country: json['country'] as String?,
    isMinor: json['is_minor'] == true,
    mergedInto: json['merged_into'] as String?,
    anonymized: json['anonymized'] == true,
    owned: json['owned'] == true,
  );

  final String id;

  /// `KZ-10001`.
  final String nysanaNo;
  final String displayName;
  final String? latinName;
  final int? birthYear;
  final String? country;
  final bool isMinor;

  /// The survivor's id when this record was merged into another.
  final String? mergedInto;
  final bool anonymized;

  /// An account is linked to this person (or to a record merged into it).
  final bool owned;

  bool get isMerged => mergedInto != null;

  @override
  bool operator ==(Object other) =>
      other is PersonBrief &&
      other.id == id &&
      other.nysanaNo == nysanaNo &&
      other.displayName == displayName &&
      other.latinName == latinName &&
      other.birthYear == birthYear &&
      other.country == country &&
      other.isMinor == isMinor &&
      other.mergedInto == mergedInto &&
      other.anonymized == anonymized &&
      other.owned == owned;

  @override
  int get hashCode => Object.hash(
    id,
    nysanaNo,
    displayName,
    latinName,
    birthYear,
    country,
    isMinor,
    mergedInto,
    anonymized,
    owned,
  );
}

/// Someone who manages (or managed) a profile.
@immutable
class ManagerInfo {
  const ManagerInfo({
    required this.userId,
    required this.relation,
    required this.createdAt,
    this.email,
    this.endedAt,
  });

  factory ManagerInfo.fromJson(Map<String, dynamic> json) => ManagerInfo(
    userId: json['user_id'] as String,
    email: json['email'] as String?,
    relation: ManagerRelation.parse(json['relation']),
    createdAt: DateTime.parse(json['created_at'] as String),
    endedAt: _time(json['ended_at']),
  );

  final String userId;
  final String? email;
  final ManagerRelation relation;
  final DateTime createdAt;
  final DateTime? endedAt;

  bool get isActive => endedAt == null;
}

/// A request in the operator's queue.
@immutable
class ProfileRequest {
  const ProfileRequest({
    required this.id,
    required this.kind,
    required this.status,
    required this.createdAt,
    required this.requesterId,
    required this.person,
    this.requesterEmail,
    this.requesterHasProfile = false,
    this.note,
    this.resolvedAt,
    this.resolutionNote,
    this.resolvedByEmail,
    this.otherPerson,
    this.managers = const [],
  });

  factory ProfileRequest.fromJson(Map<String, dynamic> json) {
    final by = json['requested_by'] as Map<String, dynamic>;
    final other = json['other_person'];
    return ProfileRequest(
      id: json['id'] as String,
      kind: RequestKind.parse(json['kind']),
      status: RequestStatus.parse(json['status']),
      createdAt: DateTime.parse(json['created_at'] as String),
      note: json['note'] as String?,
      resolvedAt: _time(json['resolved_at']),
      resolutionNote: json['resolution_note'] as String?,
      resolvedByEmail: json['resolved_by_email'] as String?,
      requesterId: by['user_id'] as String,
      requesterEmail: by['email'] as String?,
      requesterHasProfile: by['has_profile'] == true,
      person: PersonBrief.fromJson(json['person'] as Map<String, dynamic>),
      otherPerson: other is Map<String, dynamic>
          ? PersonBrief.fromJson(other)
          : null,
      managers: [
        for (final m in (json['managers'] as List<dynamic>? ?? const []))
          ManagerInfo.fromJson(m as Map<String, dynamic>),
      ],
    );
  }

  final String id;
  final RequestKind kind;
  final RequestStatus status;
  final DateTime createdAt;
  final String? note;
  final DateTime? resolvedAt;
  final String? resolutionNote;
  final String? resolvedByEmail;
  final String requesterId;
  final String? requesterEmail;
  final bool requesterHasProfile;
  final PersonBrief person;
  final PersonBrief? otherPerson;

  /// Everyone who manages or managed [person], oldest first.
  final List<ManagerInfo> managers;
}

/// The operator's full view of one person.
@immutable
class PersonCard {
  const PersonCard({
    required this.brief,
    required this.familyName,
    required this.givenName,
    required this.createdAt,
    this.patronymic,
    this.birthDate,
    this.sex,
    this.names = const {},
    this.ownerEmail,
    this.ownerId,
    this.managers = const [],
    this.mergedIntoPerson,
    this.mergedFrom = const [],
    this.requests = const [],
    this.nameHide,
    this.anonymization,
  });

  factory PersonCard.fromJson(Map<String, dynamic> json) {
    final owner = json['owner'];
    final into = json['merged_into_person'];
    final names = json['names'] as Map<String, dynamic>? ?? const {};
    final hide = json['name_hide'];
    final anon = json['anonymization'];
    return PersonCard(
      brief: PersonBrief.fromJson(json),
      familyName: json['family_name'] as String,
      givenName: json['given_name'] as String,
      patronymic: json['patronymic'] as String?,
      birthDate: _date(json['birth_date']),
      sex: json['sex'] as String?,
      createdAt: DateTime.parse(json['created_at'] as String),
      names: {
        for (final e in names.entries)
          e.key: _joinName(e.value as Map<String, dynamic>),
      },
      ownerId: owner is Map<String, dynamic>
          ? owner['user_id'] as String?
          : null,
      ownerEmail: owner is Map<String, dynamic>
          ? owner['email'] as String?
          : null,
      managers: [
        for (final m in (json['managers'] as List<dynamic>? ?? const []))
          ManagerInfo.fromJson(m as Map<String, dynamic>),
      ],
      mergedIntoPerson: into is Map<String, dynamic>
          ? PersonBrief.fromJson(into)
          : null,
      mergedFrom: [
        for (final p in (json['merged_from'] as List<dynamic>? ?? const []))
          PersonBrief.fromJson(p as Map<String, dynamic>),
      ],
      requests: [
        for (final r in (json['requests'] as List<dynamic>? ?? const []))
          ProfileRequest.fromJson(r as Map<String, dynamic>),
      ],
      nameHide: hide is Map<String, dynamic> ? NameHide.fromJson(hide) : null,
      anonymization: anon is Map<String, dynamic>
          ? Anonymization.fromJson(anon)
          : null,
    );
  }

  final PersonBrief brief;
  final String familyName;
  final String givenName;
  final String? patronymic;
  final DateTime? birthDate;

  /// `m`, `f` or null.
  final String? sex;
  final DateTime createdAt;

  /// Name forms by locale (`kk`, `ru`): «Фамилия Имя Отчество».
  final Map<String, String> names;
  final String? ownerId;
  final String? ownerEmail;
  final List<ManagerInfo> managers;
  final PersonBrief? mergedIntoPerson;
  final List<PersonBrief> mergedFrom;
  final List<ProfileRequest> requests;

  /// Set when the operator hid the person's name on request (for a merged
  /// duplicate: the hide of its merge tree). Null — the usual rules apply.
  final NameHide? nameHide;

  /// The journal entry when the person (or, for a merged duplicate, its
  /// merge tree) was anonymized. Null — not anonymized.
  final Anonymization? anonymization;
}

/// The operator anonymized a person on request: personal data wiped,
/// trainings, clubs and the login deleted; results stay as «Участник № N».
@immutable
class Anonymization {
  const Anonymization({required this.at, required this.reason, this.email});

  factory Anonymization.fromJson(Map<String, dynamic> json) => Anonymization(
    at: DateTime.parse(json['at'] as String),
    reason: json['reason'] as String,
    email: json['email'] as String?,
  );

  final DateTime at;

  /// Where the request came from, as the operator wrote it.
  final String reason;

  /// The operator who did it.
  final String? email;
}

/// The operator hid a person's name on request: in tables the person is
/// «Участник № N», place and score stay; no personal page. Beats both the
/// organizer basis and the person's own consent.
@immutable
class NameHide {
  const NameHide({required this.hiddenAt, this.note, this.email});

  factory NameHide.fromJson(Map<String, dynamic> json) => NameHide(
    hiddenAt: DateTime.parse(json['hidden_at'] as String),
    note: json['note'] as String?,
    email: json['email'] as String?,
  );

  final DateTime hiddenAt;

  /// Who asked and how, as the operator wrote it.
  final String? note;

  /// The operator who hid it.
  final String? email;
}

String _joinName(Map<String, dynamic> form) => [
  form['family_name'],
  form['given_name'],
  form['patronymic'],
].whereType<String>().where((s) => s.trim().isNotEmpty).join(' ');

DateTime? _time(Object? value) =>
    value is String ? DateTime.parse(value) : null;

DateTime? _date(Object? value) =>
    value is String ? DateTime.parse(value) : null;

/// A tournament in the operator's list (`operator_tournaments`) with its
/// «major tournament» mark (T17): everyone who shot in a major tournament
/// gets its badge in their profile.
@immutable
class OperatorTournament {
  const OperatorTournament({
    required this.id,
    required this.slug,
    required this.names,
    required this.startsOn,
    required this.status,
    required this.isPublic,
    required this.major,
  });

  factory OperatorTournament.fromJson(Map<String, dynamic> json) =>
      OperatorTournament(
        id: json['id'] as String,
        slug: json['slug'] as String,
        names: switch (json['name']) {
          final Map<String, dynamic> m => {
            for (final e in m.entries)
              if (e.value is String) e.key: e.value as String,
          },
          final String s => {'': s},
          _ => const {},
        },
        startsOn: DateTime.parse(json['starts_on'] as String),
        status: json['status'] as String,
        isPublic: json['visibility'] == 'public',
        major: json['major'] == true,
      );

  final String id;
  final String slug;

  /// Name by language code.
  final Map<String, String> names;
  final DateTime startsOn;

  /// `draft`, `entries_open`, `running`, `closed` or `archived`.
  final String status;
  final bool isPublic;
  final bool major;

  /// The name in [languageCode], else Russian, Kazakh, any, the slug.
  String name(String languageCode) =>
      names[languageCode] ??
      names['ru'] ??
      names['kk'] ??
      (names.values.isEmpty ? slug : names.values.first);
}
