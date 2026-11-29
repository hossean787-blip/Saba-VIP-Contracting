import 'package:sqflite/sqflite.dart';

/// v6 -> v7: additive documented contract adjustment ledger.
/// Lines are immutable: a wrong entry is corrected with a new, documented
/// opposite line instead of rewriting or deleting financial history.
const adjustmentV7Sql = <String>[
  r'''CREATE TABLE contract_adjustments (
    id INTEGER PRIMARY KEY,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    adjustment_date TEXT NOT NULL,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 3 AND 160),
    basis_ref TEXT NOT NULL CHECK(length(trim(basis_ref)) BETWEEN 3 AND 160),
    amount_rial INTEGER NOT NULL CHECK(amount_rial != 0),
    recorded_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_contract_adjustments_contract ON contract_adjustments(contract_id,adjustment_date)',
  r'''CREATE TRIGGER contract_adjustment_value_guard
    BEFORE INSERT ON contract_adjustments
    BEGIN
      SELECT RAISE(ABORT,'adjusted contract value cannot be negative')
      WHERE (SELECT amount_rial FROM contracts WHERE id=NEW.contract_id) +
        (SELECT COALESCE(SUM(amount_rial),0) FROM contract_adjustments
          WHERE contract_id=NEW.contract_id) + NEW.amount_rial < 0;
    END''',
  r'''CREATE TRIGGER contract_adjustment_no_update
    BEFORE UPDATE ON contract_adjustments
    BEGIN SELECT RAISE(ABORT,'contract adjustment is immutable'); END''',
  r'''CREATE TRIGGER contract_adjustment_no_delete
    BEFORE DELETE ON contract_adjustments
    BEGIN SELECT RAISE(ABORT,'contract adjustment is immutable'); END''',
];

Future<void> upgradeAdjustmentDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 7 && newVersion >= 7) {
    for (final sql in adjustmentV7Sql) {
      await db.execute(sql);
    }
  }
}
