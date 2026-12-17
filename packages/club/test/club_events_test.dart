import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_club/nysana_club.dart';
import 'package:nysana_club/testing.dart';

final class _Mem implements KeyValue {
  final Map<String, String> m = {};
  @override
  String? get(String key) => m[key];
  @override
  Future<void> set(String key, String value) async => m[key] = value;
}

ClubEvent event({
  String id = 'e1',
  required DateTime start,
  bool? going,
  bool cancelled = false,
}) => ClubEvent(
  id: id,
  clubId: 'c1',
  kind: ClubEventKind.tournament,
  title: 'Кубок',
  startsAt: start,
  myGoing: going,
  cancelled: cancelled,
);

void main() {
  final now = DateTime(2026, 12, 14, 10);

  test('reads a row of club_events', () {
    final e = ClubEvent.fromJson({
      'id': 'e1',
      'club_id': 'c1',
      'kind': 'camp',
      'title': 'Сборы',
      'starts_at': '2026-12-20T04:00:00+00:00',
      'ends_at': null,
      'place': 'Капчагай',
      'packing': ['Лук', 'Стрелы'],
      'club_name': 'Жебе',
      'cancelled_at': '2026-12-15T04:00:00+00:00',
      'my_going': true,
      'going': 3,
      'not_going': 1,
      'can_edit': true,
    });
    expect(e.kind, ClubEventKind.camp);
    expect(e.startsAt.isUtc, isFalse);
    expect(e.packing, ['Лук', 'Стрелы']);
    expect(e.cancelled, isTrue);
    expect((e.myGoing, e.going, e.notGoing, e.canEdit), (true, 3, 1, true));
    expect(ClubEventKind.fromWire('party'), ClubEventKind.other);
  });

  test('cache keeps events across a restart', () async {
    final store = _Mem();
    final e = event(start: DateTime(2026, 12, 20, 9), going: false);
    await EventCache(store).save([e]);
    final back = EventCache(store).load()!;
    expect(back.single.startsAt, e.startsAt);
    expect(back.single.myGoing, isFalse);
    store.m['nysana.club.events'] = 'oops';
    expect(EventCache(store).load(), isNull);
  });

  test('changing my answer moves the counts', () {
    final e = event(start: now, going: true);
    final e2 = ClubEvent.fromJson({...e.toJson(), 'going': 2, 'not_going': 0});
    final no = e2.copyWith(myGoing: false);
    expect((no.going, no.notGoing), (1, 1));
    final none = no.copyWith(clearGoing: true);
    expect((none.myGoing, none.going, none.notGoing), (null, 1, 0));
  });

  test('reminders: the eve at 19:00 and an hour before', () {
    final r = planEventReminders([
      event(start: DateTime(2026, 12, 16, 9)),
    ], now);
    expect(
      [for (final x in r) x.fireAt],
      [DateTime(2026, 12, 15, 19), DateTime(2026, 12, 16, 8)],
    );
    expect([for (final x in r) x.id], [41100, 41101]);
    expect(r.first.eve, isTrue);
  });

  test('no reminders for «не иду», cancelled or past times', () {
    final r = planEventReminders([
      event(id: 'no', start: DateTime(2026, 12, 16, 9), going: false),
      event(id: 'x', start: DateTime(2026, 12, 16, 9), cancelled: true),
      // Today at 18:00: the eve has passed, the hour-before is still ahead.
      event(id: 'today', start: DateTime(2026, 12, 14, 18)),
    ], now);
    expect([for (final x in r) (x.event.id, x.eve)], [('today', false)]);
  });

  test('a dot when something is newer than the last visit', () {
    final news = (
      clubId: 'c1',
      lastPost: DateTime(2026, 12, 14, 9),
      lastEvent: null,
    );
    expect(hasNews(news, null), isTrue);
    expect(hasNews(news, DateTime(2026, 12, 14, 8)), isTrue);
    expect(hasNews(news, DateTime(2026, 12, 14, 10)), isFalse);
    expect(
      hasNews((clubId: 'c1', lastPost: null, lastEvent: null), null),
      isFalse,
    );
  });

  test('packing ticks stay on the phone', () async {
    final store = _Mem();
    await PackingTicks(store).save('e1', {'Лук'});
    expect(PackingTicks(store).load('e1'), {'Лук'});
    expect(PackingTicks(store).load('e2'), isEmpty);
  });

  test('fake: members answer, leaders edit, one pinned post', () async {
    final repo = FakeClubRepository(me: 'u1');
    final club = repo.seed(
      name: 'Жебе',
      members: {
        'u1': ('Я', {ClubRole.head}, MemberStatus.active),
        'u2': ('Айбек', {}, MemberStatus.active),
      },
    );
    final id = await repo.saveEvent(
      club,
      ClubEventDraft(
        kind: ClubEventKind.camp,
        title: 'Сборы',
        startsAt: DateTime.now().add(const Duration(days: 2)),
        packing: const ['Лук', ' '],
      ),
    );
    await repo.rsvp(id, true);
    final e = (await repo.events(club)).single;
    expect((e.myGoing, e.going), (true, 1));
    expect(e.packing, ['Лук']);
    await repo.savePost(club, 'Первое', pinned: true);
    final second = await repo.savePost(club, 'Второе', pinned: true);
    final posts = await repo.posts(club);
    expect(posts.first.id, second);
    expect(posts.where((p) => p.pinned), hasLength(1));
    expect((await repo.news()).single.lastPost, isNotNull);
  });
}
