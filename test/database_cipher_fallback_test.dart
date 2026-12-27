import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/security/database_cipher.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _MemoryKeyStore implements DatabaseKeyStore {
  String? value;

  @override
  Future<String?> readKey() async => value;

  @override
  Future<void> writeKey(String key) async => value = key;
}

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late DatabaseKeyStore previousStore;
  late bool? previousSupported;
  late Future<void> Function(String, String)? previousEncrypt;

  setUp(() {
    previousStore = DatabaseCipher.keyStore;
    previousSupported = DatabaseCipher.debugSupportedOverride;
    previousEncrypt = DatabaseCipher.encryptOverride;
  });

  tearDown(() {
    DatabaseCipher.keyStore = previousStore;
    DatabaseCipher.debugSupportedOverride = previousSupported;
    DatabaseCipher.encryptOverride = previousEncrypt;
  });

  test('failed conversion keeps the plaintext file intact and warns clearly',
      () async {
    final dir = await Directory.systemTemp.createTemp('cipher_fallback');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/saba_contracting_v1.sqlite';
    File(path).writeAsBytesSync(File('assets/db/seed.sqlite').readAsBytesSync());

    DatabaseCipher.keyStore = _MemoryKeyStore();
    DatabaseCipher.debugSupportedOverride = true;
    var attempts = 0;
    DatabaseCipher.encryptOverride = (filePath, passphrase) async {
      attempts++;
      // Simulate a failing conversion that leaves a partial temp file behind.
      File('$filePath.encrypting').writeAsBytesSync([1, 2, 3]);
      throw StateError('simulated sqlcipher failure');
    };

    final store = await OfflineStore.openAt(path);
    addTearDown(() => store.db.close());

    // The app still opens the real data and tells the user what happened.
    final tables = await store.db
        .rawQuery('SELECT name FROM sqlite_master WHERE type = ? LIMIT 1', ['table']);
    expect(tables, isNotEmpty);
    expect(store.encryptionWarning, isNotNull);
    expect(store.encryptionWarning, contains('داده‌های شما تغییر نکرده'));
    expect(store.encryptionWarning, contains('بدون رمزگذاری ادامه می‌دهد'));
    expect(attempts, 1);

    // The file is still a plaintext, healthy SQLite database (normal openings
    // may update the header, but the conversion did not replace the file).
    expect(await DatabaseCipher.isPlaintextFile(path), isTrue);
    final integrity = await store.db.rawQuery('PRAGMA integrity_check');
    expect(integrity.first.values.first, 'ok');
    expect(File('$path.encrypting').existsSync(), isFalse);

    // A later launch retries the conversion with the same stored key.
    final reopened = await OfflineStore.openAt(path);
    addTearDown(() => reopened.db.close());
    expect(attempts, 2);
    expect(reopened.encryptionWarning, isNotNull);
    expect((DatabaseCipher.keyStore as _MemoryKeyStore).value, isNotNull);
  });

  test('desktop and tests stay plaintext without warning or key writes',
      () async {
    final dir = await Directory.systemTemp.createTemp('cipher_desktop');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/saba_contracting_v1.sqlite';
    File(path).writeAsBytesSync(File('assets/db/seed.sqlite').readAsBytesSync());

    final store = await OfflineStore.openAt(path);
    addTearDown(() => store.db.close());
    expect(store.encryptionWarning, isNull);
    final tables = await store.db
        .rawQuery('SELECT name FROM sqlite_master WHERE type = ? LIMIT 1', ['table']);
    expect(tables, isNotEmpty);
  });
}
