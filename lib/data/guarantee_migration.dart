import 'package:sqflite/sqflite.dart';

/// v7 -> v8 (part 2): contract guarantees with release/claim lifecycle.
/// Financial terms are immutable after registration; history is never deleted.
const guaranteeV8Sql = <String>[
  r'''CREATE TABLE contract_guarantees (
    id INTEGER PRIMARY KEY,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    kind TEXT NOT NULL
      CHECK(kind IN ('performance','advance','retention','other')),
    guarantee_no TEXT NOT NULL
      CHECK(length(trim(guarantee_no)) BETWEEN 2 AND 80),
    issuer TEXT NOT NULL CHECK(length(trim(issuer)) BETWEEN 2 AND 120),
    amount_rial INTEGER NOT NULL CHECK(amount_rial > 0),
    issue_date TEXT NOT NULL,
    expiry_date TEXT NOT NULL,
    basis_ref TEXT NOT NULL CHECK(length(trim(basis_ref)) BETWEEN 3 AND 160),
    status TEXT NOT NULL DEFAULT 'ACTIVE'
      CHECK(status IN ('ACTIVE','RELEASED','CLAIMED')),
    status_note TEXT CHECK(status_note IS NULL OR length(status_note) <= 300),
    decided_at TEXT,
    recorded_at TEXT NOT NULL DEFAULT (datetime('now')),
    CHECK(expiry_date >= issue_date)
  )''',
  'CREATE INDEX idx_contract_guarantees_contract ON contract_guarantees(contract_id,expiry_date)',
  r'''CREATE TRIGGER guarantee_terms_immutable
    BEFORE UPDATE OF contract_id,kind,guarantee_no,issuer,amount_rial,
      issue_date,expiry_date,basis_ref ON contract_guarantees
    BEGIN SELECT RAISE(ABORT,'guarantee terms are immutable'); END''',
  r'''CREATE TRIGGER guarantee_status_once
    BEFORE UPDATE OF status ON contract_guarantees
    WHEN OLD.status != 'ACTIVE' AND NEW.status != OLD.status
    BEGIN SELECT RAISE(ABORT,'guarantee status is final'); END''',
  r'''CREATE TRIGGER guarantee_delete_guard
    BEFORE DELETE ON contract_guarantees
    BEGIN SELECT RAISE(ABORT,'guarantee history cannot be deleted'); END''',
];

Future<void> upgradeGuaranteeDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 8 && newVersion >= 8) {
    for (final sql in guaranteeV8Sql) {
      await db.execute(sql);
    }
  }
}
