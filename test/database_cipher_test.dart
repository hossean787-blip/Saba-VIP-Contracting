import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/security/database_cipher.dart';

void main() {
  test('passphrase holds 32 random bytes as unpadded base64url', () {
    final seen = <String>{};
    for (var i = 0; i < 50; i++) {
      final passphrase = DatabaseCipher.generatePassphrase();
      expect(base64Url.decode('$passphrase='), hasLength(32));
      expect(passphrase.contains('='), isFalse);
      expect(passphrase.contains('+'), isFalse);
      expect(passphrase.contains('/'), isFalse);
      seen.add(passphrase);
    }
    expect(seen, hasLength(50));
  });

  test('plaintext SQLite header is detected and encrypted headers are not',
      () {
    final header = utf8.encode(DatabaseCipher.plaintextHeader);
    expect(DatabaseCipher.looksLikePlaintextSqlite(header), isTrue);
    expect(DatabaseCipher.looksLikePlaintextSqlite([...header, 99]), isTrue);
    expect(
        DatabaseCipher.looksLikePlaintextSqlite(
            utf8.encode('SQLite format 2\u0000')),
        isFalse);
    expect(
        DatabaseCipher.looksLikePlaintextSqlite(header.sublist(0, 15)), isFalse);
    // A SQLCipher database has a random page-1 header.
    expect(DatabaseCipher.looksLikePlaintextSqlite(List<int>.filled(16, 7)),
        isFalse);
    expect(DatabaseCipher.looksLikePlaintextSqlite(const []), isFalse);
  });

  test('isPlaintextFile reads the header and rejects missing files', () async {
    final dir = await Directory.systemTemp.createTemp('cipher_test');
    addTearDown(() => dir.delete(recursive: true));
    final plain = File('${dir.path}/plain.sqlite')
      ..writeAsBytesSync(utf8.encode('${DatabaseCipher.plaintextHeader}rest'));
    expect(await DatabaseCipher.isPlaintextFile(plain.path), isTrue);
    final encrypted = File('${dir.path}/enc.sqlite')
      ..writeAsBytesSync(List<int>.filled(64, 42));
    expect(await DatabaseCipher.isPlaintextFile(encrypted.path), isFalse);
    expect(await DatabaseCipher.isPlaintextFile('${dir.path}/missing.sqlite'),
        isFalse);
  });

  test('missing key is created once and then reused', () async {
    final store = _MemoryKeyStore();
    final previous = DatabaseCipher.keyStore;
    DatabaseCipher.keyStore = store;
    addTearDown(() => DatabaseCipher.keyStore = previous);
    final first = await DatabaseCipher.passphraseForOpen();
    final second = await DatabaseCipher.passphraseForOpen();
    expect(second, first);
    expect(store.writes, 1);
    expect(first.length, greaterThanOrEqualTo(43));
  });
}

class _MemoryKeyStore implements DatabaseKeyStore {
  String? value;
  int writes = 0;

  @override
  Future<String?> readKey() async => value;

  @override
  Future<void> writeKey(String key) async {
    writes++;
    value = key;
  }
}
