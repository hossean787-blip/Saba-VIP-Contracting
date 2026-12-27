import 'package:sqflite/sqflite.dart';

/// v18 -> v19: small encrypted key/value settings table. The first key is
/// `operator_name`: the real person whose name is written to the financial
/// audit trail instead of the generic actor «سیستم».
const operatorSettingV19Sql = <String>[
  r'''CREATE TABLE app_settings (
    key TEXT PRIMARY KEY CHECK(length(trim(key)) BETWEEN 1 AND 80),
    value TEXT NOT NULL CHECK(length(value) <= 500),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
];

Future<void> upgradeOperatorSettingDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 19 && newVersion >= 19) {
    for (final sql in operatorSettingV19Sql) {
      await db.execute(sql);
    }
  }
}
