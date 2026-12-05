import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';

const _iterations = 180000;

Future<Map<String, String>> hashPassword(String password) async {
  if (password.length < 12) {
    throw ArgumentError('password must be at least 12 characters');
  }
  final salt = _random(16);
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);
  return {
    'salt': base64Encode(salt),
    'hash': base64Encode(await key.extractBytes()),
  };
}

Future<bool> verifyPassword(
  String password,
  String saltBase64,
  String hashBase64,
) async {
  final salt = base64Decode(saltBase64);
  final expected = base64Decode(hashBase64);
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);
  final actual = await key.extractBytes();
  if (actual.length != expected.length) return false;
  var diff = 0;
  for (var i = 0; i < actual.length; i++) {
    diff |= actual[i] ^ expected[i];
  }
  return diff == 0;
}

/// Synchronous PBKDF2-HMAC-SHA256 for the SQLite store's single-threaded API.
/// It uses the same iteration count as the async helper above.
Map<String, String> hashPasswordSync(String password) {
  if (password.length < 12) {
    throw ArgumentError('password must be at least 12 characters');
  }
  final salt = _random(16);
  final derived = _pbkdf2Sync(utf8.encode(password), salt, _iterations);
  return {'salt': base64Encode(salt), 'hash': base64Encode(derived)};
}

bool verifyPasswordSync(String password, String saltBase64, String hashBase64) {
  try {
    final salt = base64Decode(saltBase64);
    final expected = base64Decode(hashBase64);
    final actual = _pbkdf2Sync(utf8.encode(password), salt, _iterations);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  } catch (_) {
    return false;
  }
}

List<int> _pbkdf2Sync(List<int> password, List<int> salt, int iterations) {
  final hmac = crypto.Hmac(crypto.sha256, password);
  final block = <int>[...salt, 0, 0, 0, 1];
  var u = hmac.convert(block).bytes;
  final result = List<int>.from(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return result;
}

String issueToken(String secret, int userId, {Duration? ttl}) {
  final exp =
      DateTime.now()
          .add(ttl ?? const Duration(hours: 12))
          .millisecondsSinceEpoch;
  final payload = base64Url.encode(
    utf8.encode(jsonEncode({'sub': userId, 'exp': exp})),
  );
  final signature = _hmac(secret, payload);
  return '$payload.$signature';
}

int? verifyToken(String secret, String token) {
  final parts = token.split('.');
  if (parts.length != 2) return null;
  if (_hmac(secret, parts[0]) != parts[1]) return null;
  try {
    final json = jsonDecode(utf8.decode(base64Url.decode(parts[0])));
    if (json is! Map<String, dynamic>) return null;
    final exp = json['exp'] as int?;
    final sub = json['sub'] as int?;
    if (exp == null || sub == null) return null;
    if (DateTime.now().millisecondsSinceEpoch > exp) return null;
    return sub;
  } catch (_) {
    return null;
  }
}

String _hmac(String secret, String payload) {
  final hmac = crypto.Hmac(crypto.sha256, utf8.encode(secret));
  final digest = hmac.convert(utf8.encode(payload));
  return base64Url.encode(digest.bytes);
}

List<int> _random(int length) {
  final rng = Random.secure();
  return List<int>.generate(length, (_) => rng.nextInt(256));
}
