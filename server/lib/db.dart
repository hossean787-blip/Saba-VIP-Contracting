import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// Shared transactional SQLite database for the portal API. The app database
/// (Flutter) and this server database are separate stores; the server is the
/// single source of truth for multi-device account data.
const schemaVersion = 1;

const _schemaV1 = <String>[
  '''CREATE TABLE companies (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  '''CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    company_id INTEGER NOT NULL REFERENCES companies(id),
    username TEXT NOT NULL,
    display_name TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    salt TEXT NOT NULL,
    role TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'ACTIVE',
    failed_attempts INTEGER NOT NULL DEFAULT 0,
    locked_until TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, username)
  )''',
  '''CREATE TABLE sessions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER NOT NULL REFERENCES users(id),
    token_hash TEXT NOT NULL UNIQUE,
    device_id TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    expires_at TEXT NOT NULL,
    revoked_at TEXT
  )''',
  '''CREATE TABLE contracts (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id),
    title TEXT,
    amount_rial INTEGER NOT NULL DEFAULT 0
  )''',
  '''CREATE TABLE contract_grants (
    user_id INTEGER NOT NULL REFERENCES users(id),
    contract_id INTEGER NOT NULL REFERENCES contracts(id),
    PRIMARY KEY (user_id, contract_id)
  )''',
  '''CREATE TABLE sync_records (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    company_id INTEGER NOT NULL REFERENCES companies(id),
    client_key TEXT NOT NULL,
    entity_type TEXT NOT NULL,
    entity_id INTEGER NOT NULL,
    operation TEXT NOT NULL,
    payload TEXT NOT NULL,
    revision INTEGER NOT NULL,
    device_id TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, client_key)
  )''',
  'CREATE INDEX idx_sync_records_company ON sync_records(company_id,id)',
  '''CREATE TABLE audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    company_id INTEGER,
    user_id INTEGER,
    action TEXT NOT NULL,
    entity_type TEXT,
    entity_id INTEGER,
    detail TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_audit_company ON audit_log(company_id,id)',
];

class ServerDatabase {
  ServerDatabase._(this.db, this.path);

  final Database db;
  final String path;

  static ServerDatabase open(String path) {
    final directory = File(path).parent;
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final db = sqlite3.open(path);
    db.execute('PRAGMA journal_mode=WAL');
    db.execute('PRAGMA foreign_keys=ON');
    db.execute('PRAGMA busy_timeout=5000');
    final current =
        db.select('PRAGMA user_version').first['user_version'] as int;
    if (current > schemaVersion) {
      db.dispose();
      throw StateError('Server database schema is newer than this binary.');
    }
    if (current < schemaVersion) {
      db.execute('BEGIN IMMEDIATE');
      try {
        for (final sql in _schemaV1) {
          db.execute(sql);
        }
        db.execute('PRAGMA user_version = $schemaVersion');
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        db.dispose();
        rethrow;
      }
    }
    return ServerDatabase._(db, path);
  }

  static ServerDatabase memory() {
    final db = sqlite3.openInMemory();
    db.execute('PRAGMA foreign_keys=ON');
    db.execute('BEGIN IMMEDIATE');
    for (final sql in _schemaV1) {
      db.execute(sql);
    }
    db.execute('PRAGMA user_version = $schemaVersion');
    db.execute('COMMIT');
    return ServerDatabase._(db, ':memory:');
  }

  void execute(String sql, [List<Object?> parameters = const []]) {
    db.execute(sql, parameters);
  }

  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    return db.select(sql, parameters);
  }

  T transaction<T>(T Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Online backup using SQLite's own VACUUM INTO. The source database stays
  /// open and consistent; the caller can verify the copy separately.
  String backupTo(String destination) {
    final file = File(destination);
    if (file.existsSync()) file.deleteSync();
    file.parent.createSync(recursive: true);
    db.execute('VACUUM INTO ?', [destination]);
    return destination;
  }

  /// Restore is only permitted into a closed server. The candidate is verified
  /// with integrity_check and user_version before it replaces the live file.
  static String restoreFrom(String source, String livePath) {
    final candidate = sqlite3.open(source, mode: OpenMode.readOnly);
    try {
      final check =
          candidate.select('PRAGMA integrity_check').first.values.first;
      if (check != 'ok') {
        throw StateError('Backup integrity check failed: $check');
      }
      final version =
          candidate.select('PRAGMA user_version').first['user_version'] as int;
      if (version != schemaVersion) {
        throw StateError('Backup schema version $version is not supported.');
      }
    } finally {
      candidate.dispose();
    }
    final live = File(livePath);
    final rollback = File('$livePath.pre-restore');
    if (rollback.existsSync()) rollback.deleteSync();
    if (live.existsSync()) live.renameSync(rollback.path);
    try {
      File(source).copySync(livePath);
    } catch (_) {
      if (live.existsSync()) live.deleteSync();
      if (rollback.existsSync()) rollback.renameSync(livePath);
      rethrow;
    }
    return livePath;
  }

  void dispose() => db.dispose();
}
