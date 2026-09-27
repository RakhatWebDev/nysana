import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'clock.dart';
import 'model.dart';
import 'store.dart';

/// Формат открытого содержимого файла выгрузки (§8).
const exportFormat = 'nysana.outbox@1';

/// Формат запечатанного файла.
const sealedFormat = 'nysana.outbox.sealed@1';

/// У организации нет ключа выгрузки: выгрузка запрещена (§8).
final class ExportNotAllowed implements Exception {
  const ExportNotAllowed();
  @override
  String toString() =>
      'ExportNotAllowed: the organisation has no export key; '
      'ask the federation administrator to set one';
}

/// Файл не читается: не тот ключ, повреждён или чужой формат.
final class ExportUnreadable implements Exception {
  const ExportUnreadable(this.message);
  final String message;
  @override
  String toString() => 'ExportUnreadable: $message';
}

/// Разобранная выгрузка очереди.
final class ExportFile {
  const ExportFile({
    required this.deviceId,
    required this.tournamentId,
    required this.exportedAt,
    required this.events,
  });

  final String deviceId;
  final String tournamentId;
  final DateTime exportedAt;

  /// Конверты как в очереди (с `author_user_id`, `client_seq`, …).
  final List<Map<String, Object?>> events;

  /// Конверты для загрузки главным судьёй через `submit_events`: источник
  /// `manual_import`, автор — из файла (§8). Сервер кладёт их в карантин.
  List<Map<String, Object?>> importEnvelopes() => [
    for (final e in events) {...e, 'source': 'manual_import'},
  ];
}

final _x25519 = X25519();
final _aes = AesGcm.with256bits();
final _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
final _info = utf8.encode(exportFormat);

/// Пара ключей федерации (для админки и тестов): открытый — base64 в
/// `organization.export_public_key`, закрытый хранит федерация.
Future<({String publicKey, List<int> privateKey})>
generateExportKeyPair() async {
  final pair = await _x25519.newKeyPair();
  final pub = await pair.extractPublicKey();
  return (
    publicKey: base64.encode(pub.bytes),
    privateKey: await pair.extractPrivateKeyBytes(),
  );
}

/// Собирает недосланную очередь турнира и запечатывает её на открытый ключ
/// организации из снимка области (§8). Работает без сети.
Future<Uint8List> exportQueue(
  SyncReader store,
  Clock clock, {
  required String tournamentId,
  required String deviceId,
}) async {
  final key = (await store.scope(tournamentId))?['export_public_key'];
  if (key is! String || key.isEmpty) throw const ExportNotAllowed();
  final events = [
    for (final e in await store.outbox(tournamentId: tournamentId))
      if (e.sendState != SendState.acked) e.envelope,
  ];
  final plain = utf8.encode(
    jsonEncode({
      'format': exportFormat,
      'device_id': deviceId,
      'tournament_id': tournamentId,
      'exported_at': clock.now().toUtc().toIso8601String(),
      'events': events,
    }),
  );
  return seal(plain, key);
}

/// Запечатанный конверт: эфемерный X25519 → HKDF-SHA256 → AES-256-GCM.
/// Прочитать может только держатель закрытого ключа.
Future<Uint8List> seal(List<int> plain, String publicKeyB64) async {
  final recipient = SimplePublicKey(
    base64.decode(publicKeyB64),
    type: KeyPairType.x25519,
  );
  final eph = await _x25519.newKeyPair();
  final ephPub = await eph.extractPublicKey();
  final key = await _derive(eph, recipient, ephPub.bytes);
  final box = await _aes.encrypt(plain, secretKey: key);
  return Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'format': sealedFormat,
        'epk': base64.encode(ephPub.bytes),
        'nonce': base64.encode(box.nonce),
        'ct': base64.encode(box.cipherText),
        'mac': base64.encode(box.mac.bytes),
      }),
    ),
  );
}

/// Расшифровывает и разбирает файл выгрузки закрытым ключом федерации.
Future<ExportFile> openExport(List<int> file, List<int> privateKey) async {
  final Map<String, Object?> sealed;
  try {
    sealed = (jsonDecode(utf8.decode(file)) as Map).cast<String, Object?>();
  } on FormatException catch (e) {
    throw ExportUnreadable('not a sealed export: ${e.message}');
  }
  if (sealed['format'] != sealedFormat) {
    throw ExportUnreadable('unknown format ${sealed['format']}');
  }
  final List<int> plain;
  try {
    final me = await _x25519.newKeyPairFromSeed(privateKey);
    final myPub = await me.extractPublicKey();
    final epk = base64.decode(sealed['epk']! as String);
    final key = await _derive(
      me,
      SimplePublicKey(epk, type: KeyPairType.x25519),
      epk,
      recipientPublic: myPub.bytes,
    );
    plain = await _aes.decrypt(
      SecretBox(
        base64.decode(sealed['ct']! as String),
        nonce: base64.decode(sealed['nonce']! as String),
        mac: Mac(base64.decode(sealed['mac']! as String)),
      ),
      secretKey: key,
    );
  } on SecretBoxAuthenticationError {
    throw const ExportUnreadable('wrong key or damaged file');
  } on Object catch (e) {
    if (e is ExportUnreadable) rethrow;
    throw ExportUnreadable('damaged file: $e');
  }
  final j = (jsonDecode(utf8.decode(plain)) as Map).cast<String, Object?>();
  if (j['format'] != exportFormat) {
    throw ExportUnreadable('unknown content format ${j['format']}');
  }
  return ExportFile(
    deviceId: j['device_id']! as String,
    tournamentId: j['tournament_id']! as String,
    exportedAt: DateTime.parse(j['exported_at']! as String).toUtc(),
    events: [
      for (final e in (j['events']! as List).cast<Map<Object?, Object?>>())
        e.cast<String, Object?>(),
    ],
  );
}

/// Общий ключ: X25519(свой закрытый, чужой открытый) → HKDF с солью
/// «эфемерный открытый ‖ открытый получателя».
Future<SecretKey> _derive(
  SimpleKeyPair mine,
  SimplePublicKey theirs,
  List<int> ephemeralPublic, {
  List<int>? recipientPublic,
}) async {
  final shared = await _x25519.sharedSecretKey(
    keyPair: mine,
    remotePublicKey: theirs,
  );
  final recipient = recipientPublic ?? theirs.bytes;
  return _hkdf.deriveKey(
    secretKey: shared,
    nonce: [...ephemeralPublic, ...recipient],
    info: _info,
  );
}
