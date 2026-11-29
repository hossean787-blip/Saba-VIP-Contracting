import 'package:sqflite/sqflite.dart';

/// v7 -> v8 (part 1): documented variation orders with approval lifecycle.
/// Draft/rejected rows may be removed; approved rows are locked.
const variationV8Sql = <String>[
  r'''CREATE TABLE contract_variations (
    id INTEGER PRIMARY KEY,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    variation_no TEXT NOT NULL
      CHECK(length(trim(variation_no)) BETWEEN 1 AND 60),
    variation_date TEXT NOT NULL,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 3 AND 160),
    description TEXT CHECK(description IS NULL OR length(description) <= 500),
    amount_rial INTEGER NOT NULL,
    time_impact_days INTEGER NOT NULL DEFAULT 0
      CHECK(time_impact_days BETWEEN -3650 AND 3650),
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','REJECTED')),
    basis_ref TEXT NOT NULL CHECK(length(trim(basis_ref)) BETWEEN 3 AND 160),
    recorded_at TEXT NOT NULL DEFAULT (datetime('now')),
    decided_at TEXT,
    UNIQUE(contract_id, variation_no)
  )''',
  'CREATE INDEX idx_contract_variations_contract ON contract_variations(contract_id,variation_date)',
  r'''CREATE TRIGGER variation_no_contract_move
    BEFORE UPDATE OF contract_id ON contract_variations
    WHEN NEW.contract_id != OLD.contract_id
    BEGIN SELECT RAISE(ABORT,'cannot move variation to another contract'); END''',
  r'''CREATE TRIGGER variation_approved_locked
    BEFORE UPDATE ON contract_variations
    WHEN OLD.status = 'APPROVED'
    BEGIN SELECT RAISE(ABORT,'approved variation is locked'); END''',
  r'''CREATE TRIGGER variation_delete_guard
    BEFORE DELETE ON contract_variations
    WHEN OLD.status = 'APPROVED'
    BEGIN SELECT RAISE(ABORT,'approved variation cannot be deleted'); END''',
  r'''CREATE TRIGGER variation_decision_once
    BEFORE UPDATE OF status ON contract_variations
    WHEN OLD.status != 'DRAFT' AND NEW.status != OLD.status
    BEGIN SELECT RAISE(ABORT,'variation decision is final'); END''',
];

Future<void> upgradeVariationDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 8 && newVersion >= 8) {
    for (final sql in variationV8Sql) {
      await db.execute(sql);
    }
  }
}
