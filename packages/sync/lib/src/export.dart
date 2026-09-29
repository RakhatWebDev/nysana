import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'clock.dart';
import 'model.dart';
import 'signing.dart';
import 'store.dart';

/// Формат открытого содержимого файла выгрузки (§8). `@2` — события
/// подписаны устройством автора (I5); файлы `@1` не выпускались и не
/// читаются.
const exportFormat = 'nysana.outbox@2';

/// Формат запечатанного файла.
const sealedFormat = 'nysana.outbox.sealed@2';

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

/// Устройство, как его знает сервер: владелец, открытый ключ подписи и
/// отозвано ли оно (RPC `device_signing_key`).
final class DeviceSigningKey {
  const DeviceSigningKey({
    required this.userId,
    required this.publicKey,
    required this.revoked,
  });

  final String userId;

  /// base64 открытого ключа Ed25519; `null` — устройство без ключа.
  final String? publicKey;
  final bool revoked;
}

/// Откуда проверка файла берёт ключи устройств (§8, I5). В админке —
/// [SupabaseDeviceKeys] под сессией главного судьи.
abstract interface class DeviceKeys {
  /// Устройство [deviceId], работавшее в турнире [tournamentId]; `null` —
  /// сервер такого устройства в турнире не знает.
  Future<DeviceSigningKey?> signingKey(String tournamentId, String deviceId);
}

/// Событие файла, прошедшее проверку: подпись верна, устройство — автора.
final class ExportEvent {
  const ExportEvent(this.envelope, {required this.deviceRevoked});

  /// Конверт как в очереди (с `author_user_id`, `client_seq`, `sig`, …).
  final Map<String, Object?> envelope;

  /// Устройство потом отозвано. Подпись всё равно действительна: отзыв не
  /// делает прежнюю историю поддельной (для сведения главного судьи).
  final bool deviceRevoked;
}

/// Событие файла, не прошедшее проверку: загрузить его нельзя.
final class RejectedExportEvent {
  const RejectedExportEvent(this.envelope, this.reason);

  final Map<String, Object?> envelope;

  /// `unsigned`, `tournament_mismatch`, `unknown_device`,
  /// `no_signing_key`, `author_mismatch`, `bad_signature`.
  final String reason;
}

/// Разобранная и проверенная выгрузка очереди. Создаётся только
/// [openExport]: непроверенные события в [importEnvelopes] не попадают.
final class ExportFile {
  const ExportFile._({
    required this.deviceId,
    required this.tournamentId,
    required this.exportedAt,
    required this.events,
    required this.rejected,
  });

  /// Устройство, с которого выгружено (на общем планшете у каждого автора
  /// своё — проверяется устройство каждого события).
  final String deviceId;
  final String tournamentId;
  final DateTime exportedAt;

  /// События с верной подписью устройства их автора.
  final List<ExportEvent> events;

  /// События, не прошедшие проверку, с причиной.
  final List<RejectedExportEvent> rejected;

  /// Конверты для загрузки главным судьёй через `submit_events`: только
  /// проверенные, источник `manual_import`, автор — из файла (§8). Сервер
  /// кладёт их в карантин.
  List<Map<String, Object?>> importEnvelopes() => [
    for (final e in events) {...e.envelope, 'source': 'manual_import'},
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
/// организации из снимка области (§8). Работает без сети. Конверты — с
/// подписью устройства автора (`sig`) и его `device_id`.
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

/// Расшифровывает файл выгрузки закрытым ключом федерации и проверяет
/// каждое событие (I5): подпись есть; `tournament_id` события — турнир
/// файла; устройство события известно серверу в этом турнире ([keys]), его
/// владелец — автор события, и подпись верна его ключом. Не прошедшие —
/// в [ExportFile.rejected], загрузить их нельзя. Ошибки [keys] (нет прав,
/// нет сети) — наружу.
Future<ExportFile> openExport(
  List<int> file,
  List<int> privateKey, {
  required DeviceKeys keys,
}) async {
  final Map<String, Object?> sealed;
  try {
    sealed = (jsonDecode(utf8.decode(file)) as Map).cast<String, Object?>();
  } on FormatException catch (e) {
    throw ExportUnreadable('not a sealed export: ${e.message}');
  }
  if (sealed['format'] != sealedFormat) {
    throw ExportUnreadable('unsupported format ${sealed['format']}');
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
  final Map<String, Object?> j;
  final List<Map<String, Object?>> envelopes;
  try {
    j = (jsonDecode(utf8.decode(plain)) as Map).cast<String, Object?>();
    if (j['format'] != exportFormat) {
      throw ExportUnreadable('unsupported content format ${j['format']}');
    }
    // Глубоко неизменяемые: проверенный конверт нельзя поменять между
    // проверкой и importEnvelopes().
    envelopes = [
      for (final e in (j['events']! as List).cast<Map<Object?, Object?>>())
        frozenJson(e)! as Map<String, Object?>,
    ];
  } on ExportUnreadable {
    rethrow;
  } on Object catch (e) {
    throw ExportUnreadable('damaged content: $e');
  }
  final tournamentId = j['tournament_id']! as String;

  final devices = <String, DeviceSigningKey?>{};
  final events = <ExportEvent>[];
  final rejected = <RejectedExportEvent>[];
  for (final e in envelopes) {
    final (reason, device) = await _check(e, tournamentId, keys, devices);
    if (reason != null) {
      rejected.add(RejectedExportEvent(e, reason));
    } else {
      events.add(ExportEvent(e, deviceRevoked: device!.revoked));
    }
  }
  return ExportFile._(
    deviceId: j['device_id']! as String,
    tournamentId: tournamentId,
    exportedAt: DateTime.parse(j['exported_at']! as String).toUtc(),
    events: events,
    rejected: rejected,
  );
}

/// Причина отказа событию [e] файла турнира [tournamentId] или устройство,
/// подпись которого верна.
Future<(String?, DeviceSigningKey?)> _check(
  Map<String, Object?> e,
  String tournamentId,
  DeviceKeys keys,
  Map<String, DeviceSigningKey?> devices,
) async {
  final deviceId = e['device_id'];
  if (e[signatureField] is! String || deviceId is! String) {
    return ('unsigned', null);
  }
  if (e['tournament_id'] != tournamentId) return ('tournament_mismatch', null);
  final device = devices.containsKey(deviceId)
      ? devices[deviceId]
      : devices[deviceId] = await keys.signingKey(tournamentId, deviceId);
  if (device == null) return ('unknown_device', null);
  final publicKey = device.publicKey;
  if (publicKey == null) return ('no_signing_key', null);
  if (device.userId != e['author_user_id']) return ('author_mismatch', null);
  if (!await verifyEnvelope(e, publicKey)) return ('bad_signature', null);
  return (null, device);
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
