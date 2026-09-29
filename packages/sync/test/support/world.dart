import 'package:nysana_core/nysana_core.dart' as core;
import 'package:nysana_sync/nysana_sync.dart';

import 'fake_server.dart';

final puta = core.altynOrdaPresetDrafts
    .firstWhere((d) => d.key == 'puta')
    .params;

/// Заявки этапа: короткое имя → uuid (ядро проверяет формат entry_id).
const ids = {
  'a': '0000000a-0000-4000-8000-000000000001',
  'b': '0000000b-0000-4000-8000-000000000002',
  'c': '0000000c-0000-4000-8000-000000000003',
};
final entries = ids.values.toList();

/// Ключ единицы ядра для заявки [entry] (короткое имя) и конца [end].
String unitKey(String entry, int end) => 'end:${ids[entry]}:$end';

final stageScope = StageScope(
  stageId: 's',
  kind: 'qualification',
  disciplineParams: puta,
  fieldEntryIds: entries,
);

Map<String, Object?> scorePayload(String entry, int end, int hits) => {
  'subject': {'subject': 'end', 'entry_id': ids[entry], 'end': end},
  'value': {
    'kind': 'arrows',
    'arrows': [for (var i = 0; i < 9; i++) i < hits ? 1 : 0],
  },
};

/// Подменный сервер с этапом квалификации и публикацией принятого.
FakeServer worldServer(Clock clock) => FakeServer(clock)
  ..autoPublish = true
  ..scopeSnapshot = {
    'stages': [stageScope.toJson()],
  };

SyncEngine engineOf(
  MemoryStore store,
  FakeServer server,
  Clock clock,
  MemoryVault vault, {
  EventSigner signer = const Ed25519Signer(),
}) => SyncEngine(
  tournamentId: 't',
  store: store,
  transport: server,
  vault: vault,
  clock: clock,
  signer: signer,
);

/// Подпись-заглушка: там, где подпись не проверяется, а цена настоящей
/// Ed25519 в чистом Dart (единицы мс на событие) не нужна — хаос-тест.
final class NoopSigner implements EventSigner {
  const NoopSigner();

  @override
  Future<({String publicKey, List<int> seed})> newKey() async => (
    publicKey: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
    seed: const <int>[0],
  );

  @override
  Future<String> sign(Map<String, Object?> envelope, List<int> seed) async =>
      'noop';
}

Future<Lease> signIn(SyncEngine engine, String user, {String? previous}) =>
    engine.signIn(
      user,
      scope: const {},
      deviceLabel: 'T1',
      platform: 'android',
      previousSecret: previous,
    );

/// Счёт единиц в сравнимом виде.
String scores(LocalStage s) => core.canonicalJson([
  for (final u
      in s.unitScores.toList()..sort(
        (a, b) => '${a.unitKey}/${a.side}'.compareTo('${b.unitKey}/${b.side}'),
      ))
    {'k': u.unitKey, 's': u.side, 'a': u.arrows, 't': u.total, 'f': u.flags},
]);
