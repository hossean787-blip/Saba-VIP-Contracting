import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;

/// Where the SQLCipher passphrase for the local database is kept.
/// Android uses Keystore-backed storage; tests can supply an in-memory store.
abstract class DatabaseKeyStore {
  Future<String?> readKey();
  Future<void> writeKey(String key);
}

/// Keystore-backed key store (RSA OAEP + AES-GCM on Android).
class SecureDatabaseKeyStore implements DatabaseKeyStore {
  const SecureDatabaseKeyStore([this.storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage storage;
  static const storageKey = 'sora.database.passphrase.v1';

  @override
  Future<String?> readKey() async {
    final value = await storage.read(key: storageKey);
    return (value == null || value.isEmpty) ? null : value;
  }

  @override
  Future<void> writeKey(String key) =>
      storage.write(key: storageKey, value: key);
}

/// At-rest protection for the application SQLite database.
///
/// On Android and iOS the database file is encrypted with SQLCipher and the
/// passphrase is random per install and kept in secure storage. On desktop
/// (used by unit tests through sqflite FFI) the database stays plaintext.
class DatabaseCipher {
  DatabaseCipher._();

  static const plaintextHeader = 'SQLite format 3\u0000';

  /// True on mobile platforms where the SQLCipher plugin is available.
  static bool get isSupported =>
      debugSupportedOverride ?? (Platform.isAndroid || Platform.isIOS);

  static DatabaseKeyStore keyStore = const SecureDatabaseKeyStore();

  /// Test hooks. Never set in production code.
  @visibleForTesting
  static bool? debugSupportedOverride;
  @visibleForTesting
  static Future<void> Function(String path, String passphrase)?
      encryptOverride;

  /// 32 random bytes as unpadded base64url (43 characters).
  static String generatePassphrase() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Returns the install passphrase, creating it on first run.
  static Future<String> passphraseForOpen() async {
    final existing = await keyStore.readKey();
    if (existing != null && existing.isNotEmpty) return existing;
    final created = generatePassphrase();
    await keyStore.writeKey(created);
    return created;
  }

  static bool looksLikePlaintextSqlite(List<int> bytes) {
    if (bytes.length < plaintextHeader.length) return false;
    for (var i = 0; i < plaintextHeader.length; i++) {
      if (bytes[i] != plaintextHeader.codeUnitAt(i)) return false;
    }
    return true;
  }

  static Future<bool> isPlaintextFile(String path) async {
    final file = File(path);
    if (!await file.exists()) return false;
    final handle = await file.open();
    try {
      final header = await handle.read(16);
      return looksLikePlaintextSqlite(header);
    } finally {
      await handle.close();
    }
  }

  /// Encrypts the existing plaintext SQLite file at [path] in place.
  ///
  /// The plaintext file is kept until the encrypted copy opens with the
  /// passphrase and passes `integrity_check` with the same `user_version`.
  /// On any failure the original file is restored and an error is thrown;
  /// no data is deleted.
  static Future<void> encryptInPlace(String path, String passphrase) async {
    final override = encryptOverride;
    if (override != null) {
      try {
        await override(path, passphrase);
      } catch (_) {
        final partial = File('$path.encrypting');
        if (await partial.exists()) {
          try {
            await partial.delete();
          } catch (_) {}
        }
        rethrow;
      }
      return;
    }
    final source = File(path);
    if (!await source.exists()) {
      throw StateError('فایل پایگاه داده برای رمزگذاری پیدا نشد.');
    }
    final targetPath = '$path.encrypting';
    final backupPath = '$path.pre-encrypt';
    final targetFile = File(targetPath);
    final backupFile = File(backupPath);
    if (await targetFile.exists()) await targetFile.delete();
    if (await backupFile.exists()) await backupFile.delete();

    int userVersion;
    try {
      userVersion = await _encryptToTarget(path, targetPath, passphrase);
    } catch (_) {
      // The original file is untouched at this stage; only drop the partial
      // encrypted copy so the next launch can retry from a clean state.
      if (await targetFile.exists()) {
        try {
          await targetFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
    await _verifyAndSwap(
        path, targetPath, backupPath, passphrase, targetFile, backupFile,
        userVersion);
  }

  /// Copies the plaintext [path] into a new SQLCipher database at [targetPath].
  /// Returns the `user_version` that was copied.
  static Future<int> _encryptToTarget(
      String path, String targetPath, String passphrase) async {
    final escapedSource = path.replaceAll("'", "''");
    int userVersion = 0;

    // Main connection is a brand-new encrypted database. The old plaintext
    // file is attached with an empty KEY (SQLCipher marks it as plaintext),
    // then sqlcipher_export copies schema, triggers and rows into main.
    // user_version is not copied by sqlcipher_export, so copy it explicitly.
    final encrypted = await cipher.openDatabase(
      targetPath,
      password: passphrase,
      singleInstance: false,
    );
    try {
      await encrypted
          .execute("ATTACH DATABASE '$escapedSource' AS plaintext KEY ''");
      final versionRows =
          await encrypted.rawQuery('PRAGMA plaintext.user_version');
      userVersion = (versionRows.isEmpty
              ? 0
              : versionRows.first.values.first as int?) ??
          0;
      await encrypted.rawQuery("SELECT sqlcipher_export('main', 'plaintext')");
      await encrypted.execute('PRAGMA main.user_version = $userVersion');
      await encrypted.execute('DETACH DATABASE plaintext');
    } finally {
      await encrypted.close();
    }
    return userVersion;
  }

  static Future<void> _verifyAndSwap(
    String path,
    String targetPath,
    String backupPath,
    String passphrase,
    File targetFile,
    File backupFile,
    int userVersion,
  ) async {
    final source = File(path);
    var verified = false;
    final check = await cipher.openDatabase(
      targetPath,
      password: passphrase,
      singleInstance: false,
    );
    try {
      final integrity = await check.rawQuery('PRAGMA integrity_check');
      final integrityOk =
          integrity.isNotEmpty && integrity.first.values.first == 'ok';
      final versionRows = await check.rawQuery('PRAGMA user_version');
      final copiedVersion = (versionRows.isEmpty
              ? 0
              : versionRows.first.values.first as int?) ??
          0;
      verified = integrityOk && copiedVersion == userVersion;
    } finally {
      await check.close();
    }
    if (!verified) {
      if (await targetFile.exists()) await targetFile.delete();
      throw StateError('رمزگذاری پایگاه داده ناموفق بود؛ داده قبلی سالم است.');
    }

    // Keep the plaintext aside while swapping; restore it if the swap fails.
    await source.rename(backupPath);
    var swapped = false;
    try {
      await targetFile.rename(path);
      swapped = true;
    } catch (_) {
      if (!await source.exists() && await backupFile.exists()) {
        await backupFile.rename(path);
      }
      rethrow;
    }
    if (swapped) {
      // Cleanup after a verified swap must never turn success into a failure.
      try {
        if (await backupFile.exists()) await backupFile.delete();
        for (final suffix in const ['-wal', '-shm', '-journal']) {
          final stale = File('$path$suffix');
          if (await stale.exists()) await stale.delete();
          final moved = File('$backupPath$suffix');
          if (await moved.exists()) await moved.delete();
        }
      } catch (_) {}
    }
  }
}
