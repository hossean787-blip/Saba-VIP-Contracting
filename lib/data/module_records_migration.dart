import 'package:sqflite/sqflite.dart';

/// v17 -> v18: records of sales invoices, payroll, fixed assets and HSE
/// incidents move from the unencrypted shared_preferences file into the
/// SQLCipher database. Existing plaintext preference values are copied once
/// by [OfflineStore] after this migration and then removed.
const moduleRecordsV18Sql = <String>[
  r'''CREATE TABLE commercial_invoices (
    id INTEGER PRIMARY KEY,
    customer TEXT NOT NULL CHECK(length(trim(customer)) BETWEEN 1 AND 200),
    amount_rial INTEGER NOT NULL CHECK(amount_rial >= 0),
    date TEXT NOT NULL CHECK(length(trim(date)) BETWEEN 4 AND 40),
    paid INTEGER NOT NULL DEFAULT 0 CHECK(paid IN (0,1))
  )''',
  r'''CREATE TABLE commercial_payroll (
    id INTEGER PRIMARY KEY,
    employee TEXT NOT NULL CHECK(length(trim(employee)) BETWEEN 1 AND 200),
    amount_rial INTEGER NOT NULL CHECK(amount_rial >= 0),
    month TEXT NOT NULL CHECK(length(trim(month)) BETWEEN 4 AND 40),
    paid INTEGER NOT NULL DEFAULT 0 CHECK(paid IN (0,1))
  )''',
  r'''CREATE TABLE commercial_assets (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 1 AND 200),
    cost_rial INTEGER NOT NULL CHECK(cost_rial >= 0),
    acquired_date TEXT NOT NULL CHECK(length(trim(acquired_date)) BETWEEN 4 AND 40)
  )''',
  r'''CREATE TABLE commercial_hse_incidents (
    id INTEGER PRIMARY KEY,
    date TEXT NOT NULL CHECK(length(trim(date)) BETWEEN 4 AND 40),
    type TEXT NOT NULL CHECK(type IN
      ('INCIDENT','NEAR_MISS','UNSAFE_ACT','SAFETY_OBSERVATION')),
    severity TEXT NOT NULL CHECK(severity IN
      ('LOW','MEDIUM','HIGH','CRITICAL')),
    description TEXT NOT NULL CHECK(length(trim(description)) BETWEEN 1 AND 2000),
    location TEXT NOT NULL DEFAULT ''
  )''',
];

Future<void> upgradeModuleRecordsDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 18 && newVersion >= 18) {
    for (final sql in moduleRecordsV18Sql) {
      await db.execute(sql);
    }
  }
}
