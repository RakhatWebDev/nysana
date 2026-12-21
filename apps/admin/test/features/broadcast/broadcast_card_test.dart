import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nysana_admin/data/broadcast_repository.dart';
import 'package:nysana_admin/data/operator_repository.dart';
import 'package:nysana_admin/features/broadcast/broadcast_card.dart';
import 'package:nysana_admin/l10n/generated/admin_localizations.dart';
import 'package:nysana_ui/nysana_ui.dart';

class _Repo implements BroadcastRepository {
  String? url;
  bool denied = false;
  final saves = <String?>[];

  @override
  Future<OpResult<String?>> settings(String tournamentId) async =>
      denied ? const OpFailed(OpError.notAuthorized) : OpOk(url);

  @override
  Future<OpResult<String?>> save(String tournamentId, String? next) async {
    saves.add(next);
    url = next;
    return OpOk(url);
  }
}

Future<void> _pump(WidgetTester tester, _Repo repo) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [broadcastRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        theme: NysanaTheme.light(),
        locale: const Locale('ru'),
        supportedLocales: AdminLocalizations.supportedLocales,
        localizationsDelegates: const [
          AdminLocalizations.delegate,
          ...NysanaUiLocalizations.localizationsDelegates,
        ],
        home: const Scaffold(body: BroadcastCard(tournamentId: 't')),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('requires consent, saves a canonical link and removes it', (
    tester,
  ) async {
    final repo = _Repo();
    await _pump(tester, repo);
    final field = find.byKey(const ValueKey('arena-video-url'));
    final save = find.byKey(const ValueKey('arena-save-video'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(field, 'https://youtu.be/abcdefghijk');
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saves, ['https://www.youtube.com/watch?v=abcdefghijk']);
    final remove = find.byKey(const ValueKey('arena-remove-video'));
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(repo.saves.last, isNull);
    expect(repo.url, isNull);
  });

  testWidgets('server denial never exposes the editor', (tester) async {
    await _pump(tester, _Repo()..denied = true);
    expect(find.byKey(const ValueKey('arena-video-url')), findsNothing);
    expect(find.byKey(const ValueKey('arena-save-video')), findsNothing);
  });
}
