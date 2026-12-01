import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// AES-256-GCM helper for encrypting SQLite snapshots and attachments at rest.
/// This is a thin wrapper around [cryptography] and is used by the backup and
/// export pipelines; the live SQLite file remains readable by sqflite.
class AtRestEncryption {
  const AtRestEncryption({this.iterations = 180000});

  final int iterations;

  Future<Uint8List> encrypt(Uint8List plain, String password) async {
    if (plain.isEmpty) throw ArgumentError('empty plaintext');
    final salt = _random(16);
    final nonce = _random(12);
    final key = await Pbkdf2(
            macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
        .deriveKeyFromPassword(password: password, nonce: salt);
    final box =
        await AesGcm.with256bits().encrypt(plain, secretKey: key, nonce: nonce);
    return Uint8List.fromList(
        [...salt, ...nonce, ...box.mac.bytes, ...box.cipherText]);
  }

  Future<Uint8List> decrypt(Uint8List cipher, String password) async {
    if (cipher.length < 16 + 12 + 16) throw ArgumentError('cipher too short');
    final salt = cipher.sublist(0, 16);
    final nonce = cipher.sublist(16, 28);
    final mac = cipher.sublist(28, 44);
    final body = cipher.sublist(44);
    final key = await Pbkdf2(
            macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256)
        .deriveKeyFromPassword(password: password, nonce: salt);
    final box = SecretBox(body, nonce: nonce, mac: Mac(mac));
    final clear = await AesGcm.with256bits().decrypt(box, secretKey: key);
    return Uint8List.fromList(clear);
  }

  List<int> _random(int length) {
    final rng = Random.secure();
    return List<int>.generate(length, (_) => rng.nextInt(256));
  }
}
