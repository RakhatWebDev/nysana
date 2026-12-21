// T09: a parent or coach sees the tournaments of a profile they manage and
// «я в турнире» on the ward's behalf.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_competitions/nysana_competitions.dart';
import 'package:nysana_competitions/testing.dart';
import 'package:nysana_id/nysana_id.dart';
import 'package:nysana_id/testing.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/app_harness.dart';

const _parentNames = PersonNames(
  base: NameForm(familyName: 'Тестов', givenName: 'Айдар'),
);

const _parent = Profile(personId: 'p9', nysanaNo: 10009, names: _parentNames);

// The sample tournament's `p-1` / `q-1` («Арман Сапаров») as the ward.
const _wardNames = PersonNames(
  base: NameForm(familyName: 'Сапаров', givenName: 'Арман'),
);

final _wardProfile = Profile(
  personId: 'w1',
  nysanaNo: 10050,
  names: _wardNames,
  birthDate: DateTime.utc(DateTime.now().year - 15, 3, 2),
  isMinorProfile: true,
);

const _ward = Ward(
  personId: 'w1',
  nysanaNo: 10050,
  names: _wardNames,
  isMinor: true,
  relation: WardRelation.parent,
);

const _name = 'Кубок Алтын Орда — демо';
const _slug = 'altyn-orda-demo';

FakeIdRepository _parentSession() => FakeIdRepository(
  const SignedInSession(
    userId: 'u1',
    profile: ProfileLoaded(_parent),
    wards: [_ward],
  ),
);

void _tall(WidgetTester tester) {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(1200, 4800);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('own profile opens the athlete’s actual tournament', (
    tester,
  ) async {
    _tall(tester);
    final app = await pumpApp(
      tester,
      id: _parentSession(),
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament()],
      )..own = sampleOwnEntries,
      location: '/me',
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('own-tournament-$_slug'));
    expect(tile, findsOneWidget);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(app.location, '/tournaments/$_slug/me');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("a parent opens the ward's tournament from the ward profile", (
    tester,
  ) async {
    _tall(tester);
    final competitions = FakeCompetitionsRepository(
      tournaments: [sampleTournament()],
      wards: {'w1': sampleOwnEntries},
    );
    final app = await pumpApp(
      tester,
      id: _parentSession(),
      profile: FakeProfileRepository()..people['w1'] = _wardProfile,
      competitions: competitions,
      location: '/me/person/w1',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('как их видит сам спортсмен'), findsOneWidget);
    expect(find.text(_name), findsOneWidget);

    final tile = find.byKey(const ValueKey('ward-tournament-$_slug'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(app.location, '/me/person/w1/tournaments/$_slug');
    // The ward's name is the title; their programmes as on «me».
    expect(find.text('Сапаров Арман'), findsOneWidget);
    expect(find.text('Сейчас стреляете: Финал'), findsOneWidget);
    expect(find.text('Квалификация: 2 место из 8'), findsOneWidget);
    expect(find.text('против Жанов Ален'), findsOneWidget);
  });

  testWidgets('a ward without tournaments: the section says so', (
    tester,
  ) async {
    _tall(tester);
    await pumpApp(
      tester,
      id: _parentSession(),
      profile: FakeProfileRepository()..people['w1'] = _wardProfile,
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament()],
      ),
      location: '/me/person/w1',
    );
    await tester.pumpAndSettle();
    expect(find.text('Пока ни одного турнира'), findsOneWidget);
    expect(find.text(_name), findsNothing);
  });

  testWidgets("the parent's own entries do not count for the ward", (
    tester,
  ) async {
    await pumpApp(
      tester,
      id: _parentSession(),
      competitions: FakeCompetitionsRepository(
        tournaments: [sampleTournament()],
        own: sampleOwnEntries,
      ),
      location: '/me/person/w1/tournaments/$_slug',
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Подопечного нет среди участников этого турнира'),
      findsOneWidget,
    );
  });

  testWidgets('a failed read of the ward entries offers a retry', (
    tester,
  ) async {
    final competitions = FakeCompetitionsRepository(
      tournaments: [sampleTournament()],
      wards: {'w1': sampleOwnEntries},
    )..error = const CompetitionsException(CompetitionsError.network);
    await pumpApp(
      tester,
      id: _parentSession(),
      competitions: competitions,
      location: '/me/person/w1/tournaments/$_slug',
      retry: (_, _) => null,
    );
    await tester.pumpAndSettle();
    expect(find.byType(ErrorBanner), findsOneWidget);
  });
}
