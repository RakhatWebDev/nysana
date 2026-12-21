import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/data/protocol_repository.dart';
import 'package:nysana_admin/features/protocols/protocol_document.dart';
import 'package:nysana_admin/features/protocols/protocol_export_card.dart';
import 'package:nysana_admin/l10n/generated/admin_localizations.dart';
import 'package:nysana_admin/l10n/generated/admin_localizations_ru.dart';
import 'package:nysana_admin/shared/files/file_access.dart';
import 'package:nysana_ui/nysana_ui.dart';

import '../../support/fake_participant_lists.dart';

Map<String, dynamic> fixture({String lifecycle = 'published'}) => {
  'schema_version': 1,
  'read_at': '2027-01-01T10:00:00Z',
  'tournament': {
    'id': 't1',
    'slug': 'cup',
    'name': {'ru': 'Кубок <2027>'},
    'starts_on': '2027-01-01',
    'ends_on': '2027-01-01',
    'venue': 'Алматы',
    'status': 'closed',
  },
  'program': {
    'competition_id': 'c1',
    'kind': 'individual',
    'discipline_key': 'jamby',
    'discipline_name': {'ru': 'Жамбы'},
    'category_key': 'men',
    'category_name': {'ru': 'Мужчины'},
  },
  'stages': [
    {'seq': 1, 'kind': 'qualification', 'lifecycle': lifecycle},
    {'seq': 2, 'kind': 'elimination', 'lifecycle': 'published'},
  ],
  'final_rows': [
    {
      'place': 1,
      'bib': '7',
      'status': 'active',
      'display': {'placeholder': true, 'bib': '7'},
      'delegation_name': {'ru': '=HYPERLINK("bad")'},
      'country': 'KZ',
    },
    {
      'place': 2,
      'bib': '8',
      'status': 'active',
      'display': {'family_name': '<script>bad</script>', 'given_name': 'А'},
      'delegation_name': {'ru': 'Клуб'},
      'country': 'KZ',
    },
  ],
  'standings': [
    {
      'seq': 1,
      'kind': 'qualification',
      'rank': 1,
      'total': 42,
      'bib': '7',
      'status': 'active',
      'display': {'placeholder': true, 'bib': '7'},
      'delegation_name': {'ru': 'Клуб'},
      'country': 'KZ',
    },
  ],
};

class _Repo implements ProtocolRepository {
  _Repo(this.result);
  final OpResult<PublishedProgramProtocol?> result;
  final calls = <String>[];
  @override
  Future<OpResult<PublishedProgramProtocol?>> published(
    String t,
    String c,
  ) async {
    calls.add('$t/$c');
    return result;
  }
}

void main() {
  test('rejects a certified or incomplete protocol', () {
    expect(
      () => PublishedProgramProtocol.fromJson(fixture(lifecycle: 'certified')),
      throwsFormatException,
    );
    final empty = fixture()..['final_rows'] = <Object?>[];
    expect(
      () => PublishedProgramProtocol.fromJson(empty),
      throwsFormatException,
    );
  });

  test(
    'HTML is escaped, CSV does not execute formulas, hidden remains hidden',
    () {
      final p = PublishedProgramProtocol.fromJson(fixture());
      final l = AdminLocalizationsRu();
      final html = utf8.decode(buildProtocolHtml(p, l));
      expect(html, contains('Кубок &lt;2027&gt;'));
      expect(html, contains('&lt;script&gt;bad&lt;&#47;script&gt;'));
      expect(html, isNot(contains('<script>')));
      expect(html, contains('Участник'));
      expect(html, contains('42'));
      expect(html, contains(l.protocolDisclaimer));
      final csv = utf8.decode(buildProtocolCsv(p, l));
      expect(csv, contains("'=HYPERLINK"));
      expect(csv, contains('42'));
      expect(protocolCsvCell('  +SUM(1,2)'), startsWith('"\''));
      expect(protocolCsvCell('a"b'), '"a""b"');
      expect(protocolFileStem(p), 'nysana-protocol-cup-c1');
    },
  );

  for (final scenario in ['disabled', 'published', 'server-denied']) {
    final enabled = scenario != 'disabled';
    final denied = scenario == 'server-denied';
    testWidgets('download gate and fresh server fetch: $scenario', (
      tester,
    ) async {
      final files = FakeFileAccess();
      final repo = _Repo(
        denied
            ? const OpOk<PublishedProgramProtocol?>(null)
            : OpOk(PublishedProgramProtocol.fromJson(fixture())),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            protocolRepositoryProvider.overrideWithValue(repo),
            fileAccessProvider.overrideWithValue(files),
          ],
          child: MaterialApp(
            theme: NysanaTheme.light(),
            locale: const Locale('ru'),
            supportedLocales: AdminLocalizations.supportedLocales,
            localizationsDelegates: const [
              AdminLocalizations.delegate,
              ...NysanaUiLocalizations.localizationsDelegates,
            ],
            home: Scaffold(
              body: ProtocolExportCard(
                tournamentId: 't1',
                competitionId: 'c1',
                allPublished: enabled,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('protocol-csv'));
      expect(tester.widget<OutlinedButton>(button).onPressed == null, !enabled);
      if (enabled) {
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(repo.calls, ['t1/c1']);
        if (denied) {
          expect(files.saved, isEmpty);
          expect(
            find.text(AdminLocalizationsRu().protocolUnavailable),
            findsOneWidget,
          );
          return;
        }
        expect(files.saved.keys.single, 'nysana-protocol-cup-c1.csv');
        await tester.tap(find.byKey(const Key('protocol-html')));
        await tester.pumpAndSettle();
        expect(repo.calls, ['t1/c1', 't1/c1']);
        expect(files.saved.keys, contains('nysana-protocol-cup-c1.html'));
      } else {
        expect(repo.calls, isEmpty);
        expect(files.saved, isEmpty);
      }
    });
  }
}
