import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:nysana_core/nysana_core.dart' as core;

/// Подпись событий устройством (I5): пара Ed25519 создаётся при регистрации
/// устройства, открытый ключ — на сервере (`device.signing_public_key`),
/// закрытый — в локальном хранилище рядом с устройством. Подписывается
/// конверт очереди без поля [signatureField]: `canonicalJson` ядра, UTF-8.
const signatureField = 'sig';

final _ed25519 = Ed25519();

/// Новая пара ключей подписи: открытый — base64 32 байт (для
/// `register_device`), закрытый — 32-байтовое зерно (для хранилища).
Future<({String publicKey, List<int> seed})> generateSigningKey() async {
  final pair = await _ed25519.newKeyPair();
  final pub = await pair.extractPublicKey();
  return (
    publicKey: base64.encode(pub.bytes),
    seed: await pair.extractPrivateKeyBytes(),
  );
}

List<int> _signedBytes(Map<String, Object?> envelope) =>
    utf8.encode(core.canonicalJson({...envelope}..remove(signatureField)));

/// Подпись событий устройства: создание ключа и подпись конверта. По
/// умолчанию — [Ed25519Signer]; тесты, которым подпись не важна (хаос-тест),
/// подставляют заглушку.
abstract interface class EventSigner {
  /// Новая пара: открытый ключ (base64, на сервер) и закрытое зерно.
  Future<({String publicKey, List<int> seed})> newKey();

  /// Подпись конверта (без поля [signatureField]) закрытым зерном [seed].
  Future<String> sign(Map<String, Object?> envelope, List<int> seed);
}

/// Ed25519 ([generateSigningKey], [signEnvelope]).
final class Ed25519Signer implements EventSigner {
  const Ed25519Signer();

  @override
  Future<({String publicKey, List<int> seed})> newKey() => generateSigningKey();

  @override
  Future<String> sign(Map<String, Object?> envelope, List<int> seed) =>
      signEnvelope(envelope, seed);
}

/// Последняя пара, выведенная из зерна: вывод открытого ключа — половина
/// цены подписи, а подписывает обычно один и тот же автор подряд.
(String, SimpleKeyPair)? _lastPair;

Future<SimpleKeyPair> _pairOf(List<int> seed) async {
  final id = base64.encode(seed);
  final last = _lastPair;
  if (last != null && last.$1 == id) return last.$2;
  final pair = await _ed25519.newKeyPairFromSeed(seed);
  _lastPair = (id, pair);
  return pair;
}

/// Подпись конверта (base64) ключом с зерном [seed].
Future<String> signEnvelope(
  Map<String, Object?> envelope,
  List<int> seed,
) async {
  final sig = await _ed25519.sign(
    _signedBytes(envelope),
    keyPair: await _pairOf(seed),
  );
  return base64.encode(sig.bytes);
}

/// Подпись [signatureField] конверта верна для открытого ключа
/// [publicKeyB64]. Нет подписи или она не читается — `false`.
Future<bool> verifyEnvelope(
  Map<String, Object?> envelope,
  String publicKeyB64,
) async {
  final sig = envelope[signatureField];
  if (sig is! String) return false;
  try {
    final key = SimplePublicKey(
      base64.decode(publicKeyB64),
      type: KeyPairType.ed25519,
    );
    return await _ed25519.verify(
      _signedBytes(envelope),
      signature: Signature(base64.decode(sig), publicKey: key),
    );
  } on FormatException {
    return false;
  } on ArgumentError {
    return false;
  }
}
