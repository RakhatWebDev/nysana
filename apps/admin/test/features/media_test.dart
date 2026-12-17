import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/media_repository.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/setup_types.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/testing.dart';

import '../support/fake_operator_repository.dart';
import '../support/fake_setup_repository.dart';
import '../support/harness.dart';

final class _FakeMedia implements MediaRepository {
  _FakeMedia(this.result);
  final OpResult<MediaData> result;
  final calls = <String>[];

  @override
  Future<OpResult<MediaData>> media(String tournamentId) async {
    calls.add(tournamentId);
    return result;
  }
}

FakeSetupRepository _setup() => FakeSetupRepository(
  initial: TournamentSetup(
    tournament: SetupTournament(
      id: 't1',
      slug: 'altyn-orda-demo',
      names: const {'ru': 'Кубок Алтын Орда — демо'},
      startsOn: DateTime(2027, 1, 28),
      endsOn: DateTime(2027, 1, 30),
      venue: 'Атырау',
      timezone: 'Asia/Almaty',
      visibility: 'public',
      status: 'running',
    ),
    programs: const [],
    staff: const [],
  ),
);

MediaData _media() {
  final data = sampleTournament(finished: true);
  return MediaData(
    data: data,
    feed: MediaFeed(
      slug: data.tournament.slug,
      matches: {
        'm-sf2': MatchTimes(
          shootoff: DateTime(2027, 1, 29, 11, 12),
          start: DateTime(2027, 1, 29, 10, 58),
          end: DateTime(2027, 1, 29, 11, 12),
        ),
      },
    ),
  );
}

Future<void> _openMedia(WidgetTester tester, MediaRepository media) async {
  await pumpAdmin(
    tester,
    id: FakeIdRepository(operatorSession),
    operator: FakeOperatorRepository(people: const [], cards: const {}),
    setup: _setup(),
    media: media,
    location: '/tournaments/t1',
  );
  await tester.ensureVisible(find.text('Медиа'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Медиа'));
  await tester.pumpAndSettle();
}

void main() {
  late List<String> clipboard;
  setUp(() {
    clipboard = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  testWidgets('moments with times, copied as a list for the messenger', (
    tester,
  ) async {
    final media = _FakeMedia(OpOk(_media()));
    await _openMedia(tester, media);
    expect(media.calls, ['t1']);
    expect(find.text('около 11:12'), findsOneWidget);
    expect(
      find.text('Беков Ерлан — Сапаров Арман: перестрелка после 12:12'),
      findsOneWidget,
    );
    // Perfect rounds are hidden until asked for.
    expect(find.textContaining('идеальный раунд'), findsNothing);
    await tester.tap(find.byKey(const Key('media-perfect')));
    await tester.pumpAndSettle();
    expect(find.textContaining('идеальный раунд'), findsWidgets);

    await tester.tap(find.byKey(const Key('media-copy')));
    await tester.pumpAndSettle();
    expect(clipboard.single, startsWith('Моменты · Кубок Алтын Орда — демо'));
    expect(clipboard.single, contains('перестрелка после 12:12'));
  });

  testWidgets('a match gives YouTube titles in Kazakh and Russian', (
    tester,
  ) async {
    await _openMedia(tester, _FakeMedia(OpOk(_media())));
    final tile = find.byKey(const ValueKey('moment-shootoff-m-sf2-12'));
    await tester.tap(
      find.descendant(
        of: tile,
        matching: find.byIcon(Icons.smart_display_outlined),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Беков Ерлан против Сапаров Арман · Полуфинал · Пута · Мужчины · '
        'Кубок Алтын Орда — демо 2027',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('video-title-kk')));
    await tester.pumpAndSettle();
    expect(clipboard.single, startsWith('Беков Ерлан – Сапаров Арман'));
  });

  testWidgets('a private tournament has no moments yet', (tester) async {
    await _openMedia(
      tester,
      _FakeMedia(
        const OpOk(MediaData(feed: MediaFeed(slug: 's', isPublic: false))),
      ),
    );
    expect(
      find.text(
        'Турнир ещё не публичный: моменты появятся, когда его увидят зрители.',
      ),
      findsOneWidget,
    );
  });
}
