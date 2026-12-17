import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'club_models.dart';
import 'club_schedule.dart';

/// Why a club call failed. Codes are the `P0001` exceptions of
/// `20261219000100_club.sql`.
enum ClubError implements Exception {
  noPerson,
  notFound,
  notHead,
  notLead,
  removed,
  headMustTransfer,
  invalid,
  network,
  unknown;

  static ClubError ofCode(String? code) => switch (code) {
    'no_person' => noPerson,
    'club_not_found' => notFound,
    'club_not_head' => notHead,
    'club_not_lead' => notLead,
    'club_removed' => removed,
    'club_head_must_transfer' => headMustTransfer,
    'club_invalid' => invalid,
    _ => unknown,
  };
}

/// What a club preview by code shows: name and city only.
typedef ClubPreview = ({String id, String name, String city});

/// Clubs of the signed-in person.
abstract interface class ClubRepository {
  Future<String> create(String name, String city);
  Future<ClubPreview?> preview(String code);
  Future<void> join(String code);
  Future<void> decide(String clubId, String userId, {required bool accept});
  Future<void> setRoles(String clubId, String userId, Set<ClubRole> roles);
  Future<void> remove(String clubId, String userId);
  Future<void> leave(String clubId);
  Future<String> rotateCode(String clubId);
  Future<List<ClubSummary>> myClubs();
  Future<List<ClubMember>> roster(String clubId);

  /// Finished competitions of the club, newest first (members only).
  Future<List<ClubCompetitionSummary>> competitions(String clubId);

  /// One finished competition: table, bracket, places (members only).
  Future<ClubCompetition> competition(String compId);

  /// The club's recurring trainings (members only).
  Future<List<ClubTraining>> schedule(String clubId);

  /// The trainings of every club the person is an active member of, with
  /// the club name: what the phone sets reminders by.
  Future<List<ClubTraining>> mySchedules();

  /// Adds ([id] null) or changes a schedule row (head and leaders);
  /// returns its id. [time] is `HH:MM`.
  Future<String> saveSchedule(
    String clubId, {
    required Set<int> weekdays,
    required String time,
    String? id,
    String place = '',
    String note = '',
  });

  Future<void> deleteSchedule(String clubId, String id);

  /// Cancels ([skip] true) or brings back one [day] of a schedule row.
  Future<void> skipDay(
    String clubId,
    String id,
    DateTime day, {
    required bool skip,
  });
}

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Calls a Postgres function and returns its JSON result.
typedef ClubRpc =
    Future<Object?> Function(String function, Map<String, Object?> params);

/// [ClubRepository] over Postgres functions; [ClubRpcRepository.supabase]
/// wires it to a [SupabaseClient]. Every error becomes a [ClubError].
final class ClubRpcRepository implements ClubRepository {
  ClubRpcRepository(this._rpc, {this.isNetworkError = _always});

  factory ClubRpcRepository.supabase(
    SupabaseClient client, {
    bool Function(Object error) isNetworkError = _always,
  }) => ClubRpcRepository(
    (fn, params) => client.rpc<Object?>(fn, params: params),
    isNetworkError: isNetworkError,
  );

  final ClubRpc _rpc;

  /// Whether an error that is not the server's answer is a lost
  /// connection; by default every such error is.
  final bool Function(Object error) isNetworkError;

  static bool _always(Object _) => true;

  Future<Object?> _call(String fn, Map<String, Object?> params) async {
    try {
      return await _rpc(fn, params);
    } on PostgrestException catch (e) {
      throw ClubError.ofCode(e.message);
    } on ClubError {
      rethrow;
    } on TimeoutException {
      throw ClubError.network;
    } catch (e) {
      throw isNetworkError(e) ? ClubError.network : ClubError.unknown;
    }
  }

  List<Map<String, Object?>> _rows(Object? r) => [
    for (final x in (r as List<Object?>? ?? const []))
      (x! as Map).cast<String, Object?>(),
  ];

  @override
  Future<String> create(String name, String city) async =>
      (await _call('club_create', {'p_name': name, 'p_city': city}))! as String;

  @override
  Future<ClubPreview?> preview(String code) async {
    final rows = _rows(await _call('club_preview', {'p_code': code}));
    if (rows.isEmpty) return null;
    final r = rows.first;
    return (
      id: r['club_id']! as String,
      name: r['name']! as String,
      city: r['city']! as String,
    );
  }

  @override
  Future<void> join(String code) => _call('club_join', {'p_code': code});

  @override
  Future<void> decide(String clubId, String userId, {required bool accept}) =>
      _call('club_decide', {
        'p_club': clubId,
        'p_user': userId,
        'p_accept': accept,
      });

  @override
  Future<void> setRoles(String clubId, String userId, Set<ClubRole> roles) =>
      _call('club_set_roles', {
        'p_club': clubId,
        'p_user': userId,
        'p_roles': [for (final r in roles) r.name],
      });

  @override
  Future<void> remove(String clubId, String userId) =>
      _call('club_remove', {'p_club': clubId, 'p_user': userId});

  @override
  Future<void> leave(String clubId) => _call('club_leave', {'p_club': clubId});

  @override
  Future<String> rotateCode(String clubId) async =>
      (await _call('club_rotate_code', {'p_club': clubId}))! as String;

  @override
  Future<List<ClubSummary>> myClubs() async => [
    for (final r in _rows(await _call('my_clubs', const {})))
      ClubSummary.fromJson(r),
  ];

  @override
  Future<List<ClubMember>> roster(String clubId) async => [
    for (final r in _rows(await _call('club_roster', {'p_club': clubId})))
      ClubMember.fromJson(r),
  ];

  @override
  Future<List<ClubCompetitionSummary>> competitions(String clubId) async => [
    for (final r in _rows(await _call('club_competitions', {'p_club': clubId})))
      ClubCompetitionSummary.fromJson(r),
  ];

  @override
  Future<ClubCompetition> competition(String compId) async =>
      ClubCompetition.fromJson(
        ((await _call('club_competition', {'p_comp': compId}))! as Map).cast(),
      );
  List<ClubTraining> _trainings(Object? r) => [
    for (final x in (r as List<Object?>? ?? const []))
      ClubTraining.fromJson((x! as Map).cast<String, Object?>()),
  ];

  @override
  Future<List<ClubTraining>> schedule(String clubId) async =>
      _trainings(await _call('club_schedule', {'p_club': clubId}));

  @override
  Future<List<ClubTraining>> mySchedules() async =>
      _trainings(await _call('my_club_schedules', const {}));

  @override
  Future<String> saveSchedule(
    String clubId, {
    required Set<int> weekdays,
    required String time,
    String? id,
    String place = '',
    String note = '',
  }) async =>
      (await _call('club_schedule_save', {
            'p_club': clubId,
            'p_id': id,
            'p_weekdays': [...weekdays.toList()..sort()],
            'p_start_time': time,
            'p_place': place,
            'p_note': note,
          }))!
          as String;

  @override
  Future<void> deleteSchedule(String clubId, String id) =>
      _call('club_schedule_delete', {'p_club': clubId, 'p_id': id});

  @override
  Future<void> skipDay(
    String clubId,
    String id,
    DateTime day, {
    required bool skip,
  }) => _call('club_schedule_skip', {
    'p_club': clubId,
    'p_id': id,
    'p_day': _date(day),
    'p_skip': skip,
  });
}

/// A build without server settings: clubs need the server, so every call
/// fails with [ClubError.network].
final class UnconfiguredClubRepository implements ClubRepository {
  const UnconfiguredClubRepository();

  Never _fail() => throw ClubError.network;

  @override
  Future<String> create(String name, String city) async => _fail();
  @override
  Future<ClubPreview?> preview(String code) async => _fail();
  @override
  Future<void> join(String code) async => _fail();
  @override
  Future<void> decide(
    String clubId,
    String userId, {
    required bool accept,
  }) async => _fail();
  @override
  Future<void> setRoles(
    String clubId,
    String userId,
    Set<ClubRole> roles,
  ) async => _fail();
  @override
  Future<void> remove(String clubId, String userId) async => _fail();
  @override
  Future<void> leave(String clubId) async => _fail();
  @override
  Future<String> rotateCode(String clubId) async => _fail();
  @override
  Future<List<ClubSummary>> myClubs() async => _fail();
  @override
  Future<List<ClubMember>> roster(String clubId) async => _fail();
  @override
  Future<List<ClubCompetitionSummary>> competitions(String clubId) async =>
      _fail();
  @override
  Future<ClubCompetition> competition(String compId) async => _fail();
  @override
  Future<List<ClubTraining>> schedule(String clubId) async => _fail();
  @override
  Future<List<ClubTraining>> mySchedules() async => _fail();
  @override
  Future<String> saveSchedule(
    String clubId, {
    required Set<int> weekdays,
    required String time,
    String? id,
    String place = '',
    String note = '',
  }) async => _fail();
  @override
  Future<void> deleteSchedule(String clubId, String id) async => _fail();
  @override
  Future<void> skipDay(
    String clubId,
    String id,
    DateTime day, {
    required bool skip,
  }) async => _fail();
}
