import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'club_events.dart';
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
    'club_not_found' ||
    'club_event_not_found' ||
    'club_post_not_found' => notFound,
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

  /// People declined or removed, latest first (the head only).
  Future<List<ClubMember>> removed(String clubId);

  /// Makes a declined or removed person a member again (the head only).
  Future<void> restore(String clubId, String userId);

  /// «Это не я»: takes me off a shared board someone else kept. My copy
  /// leaves the diary, the result counts nowhere.
  Future<void> disownBoard(String compId);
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

  /// One-off events of the club from 30 days ago, by start (members only).
  Future<List<ClubEvent>> events(String clubId);

  /// Events of every club of the person that are not over yet, with the
  /// club name: the calendar and the reminders go by them.
  Future<List<ClubEvent>> myEvents();

  /// Adds ([id] null) or changes an event (head and leaders); returns its id.
  Future<String> saveEvent(String clubId, ClubEventDraft draft, {String? id});

  /// Cancels ([cancel] true) or brings back an event.
  Future<void> cancelEvent(String id, {required bool cancel});
  Future<void> deleteEvent(String id);

  /// My answer: going, not going, or `null` to take it back.
  Future<void> rsvp(String eventId, bool? going);

  /// Who answered, going first.
  Future<List<EventPerson>> eventPeople(String eventId);

  /// Announcements: the pinned one first, then newest, at most 50.
  Future<List<ClubPost>> posts(String clubId);

  /// Adds ([id] null) or changes an announcement (head, leaders, coaches).
  /// Pinning it unpins the one pinned before.
  Future<String> savePost(
    String clubId,
    String body, {
    String? id,
    bool pinned = false,
  });
  Future<void> deletePost(String id);

  /// When something last appeared in each club of the person.
  Future<List<ClubNews>> news();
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
  Future<List<ClubMember>> removed(String clubId) async => [
    for (final r in _rows(await _call('club_removed', {'p_club': clubId})))
      ClubMember.fromJson({...r, 'status': MemberStatus.removed.name}),
  ];

  @override
  Future<void> restore(String clubId, String userId) =>
      _call('club_restore', {'p_club': clubId, 'p_user': userId});

  @override
  Future<void> disownBoard(String compId) =>
      _call('training_board_disown', {'p_comp': compId});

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

  List<ClubEvent> _events(Object? r) => [
    for (final x in (r as List<Object?>? ?? const []))
      ClubEvent.fromJson((x! as Map).cast<String, Object?>()),
  ];

  @override
  Future<List<ClubEvent>> events(String clubId) async =>
      _events(await _call('club_events', {'p_club': clubId}));

  @override
  Future<List<ClubEvent>> myEvents() async =>
      _events(await _call('my_club_events', const {}));

  @override
  Future<String> saveEvent(
    String clubId,
    ClubEventDraft draft, {
    String? id,
  }) async =>
      (await _call('club_event_save', {'p_event': draft.toJson(clubId, id)}))!
          as String;

  @override
  Future<void> cancelEvent(String id, {required bool cancel}) =>
      _call('club_event_cancel', {'p_id': id, 'p_cancel': cancel});

  @override
  Future<void> deleteEvent(String id) =>
      _call('club_event_delete', {'p_id': id});

  @override
  Future<void> rsvp(String eventId, bool? going) =>
      _call('club_event_rsvp', {'p_event': eventId, 'p_going': going});

  @override
  Future<List<EventPerson>> eventPeople(String eventId) async => [
    for (final r in _rows(
      await _call('club_event_people', {'p_event': eventId}),
    ))
      EventPerson.fromJson(r),
  ];

  @override
  Future<List<ClubPost>> posts(String clubId) async => [
    for (final r in _rows(await _call('club_posts', {'p_club': clubId})))
      ClubPost.fromJson(r),
  ];

  @override
  Future<String> savePost(
    String clubId,
    String body, {
    String? id,
    bool pinned = false,
  }) async =>
      (await _call('club_post_save', {
            'p_club': clubId,
            'p_id': id,
            'p_body': body,
            'p_pinned': pinned,
          }))!
          as String;

  @override
  Future<void> deletePost(String id) => _call('club_post_delete', {'p_id': id});

  @override
  Future<List<ClubNews>> news() async => [
    for (final r in _rows(await _call('my_club_news', const {})))
      (
        clubId: r['club_id']! as String,
        lastPost: switch (r['last_post_at']) {
          final String s => DateTime.parse(s).toLocal(),
          _ => null,
        },
        lastEvent: switch (r['last_event_at']) {
          final String s => DateTime.parse(s).toLocal(),
          _ => null,
        },
      ),
  ];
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
  Future<List<ClubMember>> removed(String clubId) async => _fail();
  @override
  Future<void> restore(String clubId, String userId) async => _fail();
  @override
  Future<void> disownBoard(String compId) async => _fail();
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
  @override
  Future<List<ClubEvent>> events(String clubId) async => _fail();
  @override
  Future<List<ClubEvent>> myEvents() async => _fail();
  @override
  Future<String> saveEvent(
    String clubId,
    ClubEventDraft draft, {
    String? id,
  }) async => _fail();
  @override
  Future<void> cancelEvent(String id, {required bool cancel}) async => _fail();
  @override
  Future<void> deleteEvent(String id) async => _fail();
  @override
  Future<void> rsvp(String eventId, bool? going) async => _fail();
  @override
  Future<List<EventPerson>> eventPeople(String eventId) async => _fail();
  @override
  Future<List<ClubPost>> posts(String clubId) async => _fail();
  @override
  Future<String> savePost(
    String clubId,
    String body, {
    String? id,
    bool pinned = false,
  }) async => _fail();
  @override
  Future<void> deletePost(String id) async => _fail();
  @override
  Future<List<ClubNews>> news() async => _fail();
}
