import 'package:sqflite/sqflite.dart';

/// v19 -> v20: durable backup/restore history kept inside the encrypted
/// database. Each row records when a backup or restore happened, the file
/// name, its size, SHA-256 fingerprint and the schema version it belongs to.
const backupHistoryV20Sql = <String>[
  r'''CREATE TABLE backup_history (
    id INTEGER PRIMARY KEY,
    kind TEXT NOT NULL CHECK(kind IN ('BACKUP','RESTORE')),
    happened_at TEXT NOT NULL,
    file_name TEXT NOT NULL CHECK(length(trim(file_name)) BETWEEN 1 AND 200),
    byte_size INTEGER CHECK(byte_size IS NULL OR byte_size > 0),
    sha256 TEXT NOT NULL CHECK(length(sha256) = 64),
    schema_version INTEGER NOT NULL CHECK(schema_version >= 1),
    rollback_kept INTEGER NOT NULL DEFAULT 0 CHECK(rollback_kept IN (0,1))
  )''',
  'CREATE INDEX idx_backup_history_time ON backup_history(id DESC)',
];

Future<void> upgradeBackupHistoryDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 20 && newVersion >= 20) {
    for (final sql in backupHistoryV20Sql) {
      await db.execute(sql);
    }
  }
}
