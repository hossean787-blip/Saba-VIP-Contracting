import 'package:soora_portal_server/security.dart';

Future<void> main() async {
  const password = 'Soora-Portal-Test-Password-2026!';
  final stored = await hashPassword(password);
  if (!await verifyPassword(password, stored['salt']!, stored['hash']!)) {
    throw StateError('Valid password was rejected.');
  }
  if (await verifyPassword('incorrect-password', stored['salt']!, stored['hash']!)) {
    throw StateError('Invalid password was accepted.');
  }

  const secret = 'local-test-secret-with-at-least-32-characters';
  final token = issueToken(secret, 42);
  if (verifyToken(secret, token) != 42) {
    throw StateError('Valid token was rejected.');
  }
  if (verifyToken(secret, '$token-tampered') != null) {
    throw StateError('Tampered token was accepted.');
  }
  final expired = issueToken(secret, 42, ttl: const Duration(seconds: -1));
  if (verifyToken(secret, expired) != null) {
    throw StateError('Expired token was accepted.');
  }

  print('Portal security smoke tests passed.');
}
