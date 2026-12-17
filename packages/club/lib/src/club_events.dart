import 'dart:convert';

import 'roster_cache.dart' show KeyValue;

/// What kind of one-off club event (`club_event.kind`).
enum ClubEventKind {
  camp,
  tournament,
  meeting,
  other;

  static ClubEventKind fromWire(String? s) =>
      values.firstWhere((v) => v.name == s, orElse: () => other);
}

/// A one-off club event (`20261230000300_club_events.sql`): camp,
/// tournament, meeting or other, with «Иду / Не иду» answers and a packing
/// list each member ticks on their own phone.
final class ClubEvent {
  const ClubEvent({
    required this.id,
    required this.clubId,
    required this.kind,
    required this.title,
    required this.startsAt,
    this.endsAt,
    this.place = '',
    this.note = '',
    this.packing = const [],
    this.clubName,
    this.cancelled = false,
    this.myGoing,
    this.going = 0,
    this.notGoing = 0,
    this.canEdit = false,
    this.createdAt,
  });

  factory ClubEvent.fromJson(Map<String, Object?> j) => ClubEvent(
    id: j['id']! as String,
    clubId: j['club_id']! as String,
    kind: ClubEventKind.fromWire(j['kind'] as String?),
    title: j['title'] as String? ?? '',
    startsAt: DateTime.parse(j['starts_at']! as String).toLocal(),
    endsAt: switch (j['ends_at']) {
      final String s => DateTime.parse(s).toLocal(),
      _ => null,
    },
    place: j['place'] as String? ?? '',
    note: j['note'] as String? ?? '',
    packing: [
      for (final p in (j['packing'] as List<Object?>? ?? const []))
        p! as String,
    ],
    clubName: j['club_name'] as String?,
    cancelled: j['cancelled_at'] != null || j['cancelled'] == true,
    myGoing: j['my_going'] as bool?,
    going: (j['going'] as num?)?.toInt() ?? 0,
    notGoing: (j['not_going'] as num?)?.toInt() ?? 0,
    canEdit: j['can_edit'] as bool? ?? false,
    createdAt: switch (j['created_at']) {
      final String s => DateTime.parse(s).toLocal(),
      _ => null,
    },
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'club_id': clubId,
    'kind': kind.name,
    'title': title,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt?.toUtc().toIso8601String(),
    'place': place,
    'note': note,
    'packing': packing,
    'club_name': clubName,
    'cancelled': cancelled,
    'my_going': myGoing,
    'going': going,
    'not_going': notGoing,
    'can_edit': canEdit,
    'created_at': createdAt?.toUtc().toIso8601String(),
  };

  final String id;
  final String clubId;
  final ClubEventKind kind;
  final String title;

  /// Local time.
  final DateTime startsAt;
  final DateTime? endsAt;
  final String place;
  final String note;

  /// «Что взять»: lines of the list.
  final List<String> packing;

  /// Only in `my_club_events` rows.
  final String? clubName;

  /// The leader cancelled it; it stays in the calendar, marked.
  final bool cancelled;

  /// My answer: `true` going, `false` not going, `null` no answer yet.
  final bool? myGoing;
  final int going;
  final int notGoing;

  /// Head or leader: may change, cancel and delete it.
  final bool canEdit;
  final DateTime? createdAt;

  /// When it is over: its end, or its start when it has none.
  DateTime get lastsUntil => endsAt ?? startsAt;

  ClubEvent copyWith({bool? myGoing, bool clearGoing = false}) {
    final before = this.myGoing;
    final after = clearGoing ? null : (myGoing ?? before);
    return ClubEvent(
      id: id,
      clubId: clubId,
      kind: kind,
      title: title,
      startsAt: startsAt,
      endsAt: endsAt,
      place: place,
      note: note,
      packing: packing,
      clubName: clubName,
      cancelled: cancelled,
      myGoing: after,
      going: going - (before == true ? 1 : 0) + (after == true ? 1 : 0),
      notGoing: notGoing - (before == false ? 1 : 0) + (after == false ? 1 : 0),
      canEdit: canEdit,
      createdAt: createdAt,
    );
  }
}

/// What a leader fills in to add or change an event.
final class ClubEventDraft {
  const ClubEventDraft({
    required this.kind,
    required this.title,
    required this.startsAt,
    this.endsAt,
    this.place = '',
    this.note = '',
    this.packing = const [],
  });

  final ClubEventKind kind;
  final String title;
  final DateTime startsAt;
  final DateTime? endsAt;
  final String place;
  final String note;
  final List<String> packing;

  Map<String, Object?> toJson(String clubId, String? id) => {
    'id': ?id,
    'club_id': clubId,
    'kind': kind.name,
    'title': title.trim(),
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': endsAt?.toUtc().toIso8601String(),
    'place': place.trim(),
    'note': note.trim(),
    'packing': [
      for (final p in packing)
        if (p.trim().isNotEmpty) p.trim(),
    ],
  };
}

/// One answer on the event page (`club_event_people`).
final class EventPerson {
  const EventPerson({
    required this.userId,
    required this.going,
    this.nysanaNo,
    this.displayName,
  });

  factory EventPerson.fromJson(Map<String, Object?> j) => EventPerson(
    userId: j['user_id']! as String,
    nysanaNo: j['nysana_no'] as String?,
    displayName: j['display_name'] as String?,
    going: j['going'] as bool? ?? false,
  );

  final String userId;
  final String? nysanaNo;

  /// `null` when the person hides their name.
  final String? displayName;
  final bool going;
}

/// A club announcement (`club_posts`).
final class ClubPost {
  const ClubPost({
    required this.id,
    required this.body,
    required this.createdAt,
    this.pinned = false,
    this.authorName,
    this.canEdit = false,
  });

  factory ClubPost.fromJson(Map<String, Object?> j) => ClubPost(
    id: j['id']! as String,
    body: j['body'] as String? ?? '',
    pinned: j['pinned'] as bool? ?? false,
    createdAt: DateTime.parse(j['created_at']! as String).toLocal(),
    authorName: j['author_name'] as String?,
    canEdit: j['can_edit'] as bool? ?? false,
  );

  final String id;
  final String body;
  final bool pinned;
  final DateTime createdAt;

  /// `null` when hidden or the author's account is gone.
  final String? authorName;

  /// Head, leader or coach: may write, change, pin and delete.
  final bool canEdit;
}

/// When something last appeared in a club (`my_club_news`).
typedef ClubNews = ({String clubId, DateTime? lastPost, DateTime? lastEvent});

/// Whether [news] has something newer than [seen] (the last time the
/// person opened the club page; `null` = never).
bool hasNews(ClubNews news, DateTime? seen) {
  final last = [?news.lastPost, ?news.lastEvent];
  if (last.isEmpty) return false;
  if (seen == null) return true;
  return last.any((t) => t.isAfter(seen));
}

/// A reminder the phone shows before an event.
final class EventReminder {
  const EventReminder({
    required this.id,
    required this.fireAt,
    required this.event,
    required this.eve,
  });

  /// The notification id: [eventReminderIdBase] + its place in the plan.
  final int id;
  final DateTime fireAt;
  final ClubEvent event;

  /// `true`: the evening before at 19:00; `false`: an hour before.
  final bool eve;
}

/// Notification ids of event reminders: [eventReminderIdBase] up to
/// [eventReminderIdBase] + [maxEventReminders]. The schedule keeps
/// 41000–41059.
const eventReminderIdBase = 41100;
const maxEventReminders = 100;

/// Reminders for [events] that are still ahead of [now]: the evening
/// before at 19:00 and an hour before. Not for cancelled events and not
/// for the ones I said I will not go to.
List<EventReminder> planEventReminders(
  Iterable<ClubEvent> events,
  DateTime now,
) {
  final sorted = [...events]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final out = <EventReminder>[];
  for (final e in sorted) {
    if (e.cancelled || e.myGoing == false) continue;
    final s = e.startsAt;
    final eve = DateTime(s.year, s.month, s.day - 1, 19);
    final hour = s.subtract(const Duration(hours: 1));
    for (final (at, isEve) in [(eve, true), (hour, false)]) {
      if (!at.isAfter(now)) continue;
      if (out.length == maxEventReminders) return out;
      out.add(
        EventReminder(
          id: eventReminderIdBase + out.length,
          fireAt: at,
          event: e,
          eve: isEve,
        ),
      );
    }
  }
  return out;
}

/// The last `my_club_events` answer, so the calendar and the reminders
/// work without the internet.
final class EventCache {
  EventCache(this._store);

  final KeyValue _store;

  static const _key = 'nysana.club.events';

  Future<void> save(List<ClubEvent> events) =>
      _store.set(_key, jsonEncode([for (final e in events) e.toJson()]));

  /// `null` if nothing was saved or it cannot be read.
  List<ClubEvent>? load() {
    final raw = _store.get(_key);
    if (raw == null) return null;
    try {
      return [
        for (final x in jsonDecode(raw) as List<Object?>)
          ClubEvent.fromJson((x! as Map).cast<String, Object?>()),
      ];
    } on Object {
      return null;
    }
  }
}

/// Ticks of an event's packing list, kept on this phone only.
final class PackingTicks {
  PackingTicks(this._store);

  final KeyValue _store;

  String _key(String eventId) => 'nysana.club.packing.$eventId';

  Set<String> load(String eventId) {
    final raw = _store.get(_key(eventId));
    if (raw == null) return {};
    try {
      return {for (final x in jsonDecode(raw) as List<Object?>) x! as String};
    } on Object {
      return {};
    }
  }

  Future<void> save(String eventId, Set<String> ticked) =>
      _store.set(_key(eventId), jsonEncode([...ticked]));
}

/// When the person last opened each club page, for the dot on «Мой клуб».
final class ClubSeen {
  ClubSeen(this._store);

  final KeyValue _store;

  String _key(String clubId) => 'nysana.club.seen.$clubId';

  DateTime? load(String clubId) =>
      DateTime.tryParse(_store.get(_key(clubId)) ?? '');

  Future<void> save(String clubId, DateTime at) =>
      _store.set(_key(clubId), at.toUtc().toIso8601String());
}
