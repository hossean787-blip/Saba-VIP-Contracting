import 'package:sqflite/sqflite.dart';

/// v16 -> v17.
///
/// Version 16 declared `UNIQUE(source_type, source_id)` on `journal_entries`,
/// which made a correct revision workflow impossible: an edited document needs
/// its original entry, the reversing entry and the revised entry to coexist.
///
/// This migration rebuilds the journal tables without that constraint and
/// replaces it with the guard the workflow actually needs — at most one
/// *active* (un-reversed) entry per document — which `GlPoster` enforces inside
/// the same transaction. Every existing row and every journal line is copied
/// before the old tables are dropped; nothing is erased.
const contractingV17Sql = <String>[
  'DROP TRIGGER IF EXISTS journal_entry_balance_guard',
  'DROP TRIGGER IF EXISTS journal_entry_posted_immutable',
  'DROP TRIGGER IF EXISTS journal_entry_manual_delete_guard',
  'DROP TRIGGER IF EXISTS journal_entry_source_scope',
  'DROP TRIGGER IF EXISTS journal_line_account_scope',
  'DROP TRIGGER IF EXISTS journal_entry_closed_period_guard',
  r'''CREATE TABLE journal_entries_v17 (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    entry_no INTEGER NOT NULL CHECK(entry_no > 0),
    entry_date TEXT NOT NULL,
    description TEXT NOT NULL CHECK(length(trim(description)) BETWEEN 3 AND 300),
    source_type TEXT NOT NULL CHECK(source_type IN (
      'MANUAL','EXPENSE','PAYMENT','RECEIPT','STATEMENT',
      'INSURANCE_CERTIFICATE','PAYROLL','RETENTION_RELEASE','FINAL_STATEMENT',
      'SALES_INVOICE','SALES_RETURN','CUSTOMER_RECEIPT',
      'ASSET_ACQUISITION','ASSET_DEPRECIATION','ASSET_DISPOSAL',
      'PERIOD_CLOSE','REVERSAL')),
    source_id INTEGER,
    idempotency_key TEXT,
    reversal_of INTEGER REFERENCES journal_entries_v17(id) ON DELETE RESTRICT,
    approved_by TEXT,
    approved_at TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','POSTED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, entry_no)
  )''',
  r'''INSERT INTO journal_entries_v17
    (id, company_id, contract_id, entry_no, entry_date, description,
     source_type, source_id, idempotency_key, reversal_of, approved_by,
     approved_at, status, created_at)
    SELECT id, company_id, contract_id, entry_no, entry_date, description,
      source_type, source_id, idempotency_key, reversal_of, approved_by,
      approved_at, status, created_at
    FROM journal_entries''',
  r'''CREATE TABLE journal_lines_v17 (
    id INTEGER PRIMARY KEY,
    entry_id INTEGER NOT NULL REFERENCES journal_entries_v17(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounting_accounts(id) ON DELETE RESTRICT,
    description TEXT CHECK(description IS NULL OR length(description) <= 200),
    debit_rial INTEGER NOT NULL DEFAULT 0 CHECK(debit_rial >= 0),
    credit_rial INTEGER NOT NULL DEFAULT 0 CHECK(credit_rial >= 0),
    CHECK((debit_rial > 0 AND credit_rial = 0)
       OR (credit_rial > 0 AND debit_rial = 0))
  )''',
  r'''INSERT INTO journal_lines_v17 (id, entry_id, account_id, description,
      debit_rial, credit_rial)
    SELECT id, entry_id, account_id, description, debit_rial, credit_rial
    FROM journal_lines''',
  'DROP TABLE journal_lines',
  'DROP TABLE journal_entries',
  'ALTER TABLE journal_entries_v17 RENAME TO journal_entries',
  'ALTER TABLE journal_lines_v17 RENAME TO journal_lines',
  'CREATE INDEX idx_journal_entries_company ON journal_entries(company_id,entry_date,entry_no)',
  'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)',
  'CREATE INDEX idx_journal_lines_account ON journal_lines(account_id)',
  r'''CREATE UNIQUE INDEX idx_journal_entries_idempotency
    ON journal_entries(company_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL''',
  r'''CREATE UNIQUE INDEX idx_journal_entries_one_reversal
    ON journal_entries(company_id, reversal_of)
    WHERE reversal_of IS NOT NULL''',
  'CREATE INDEX idx_journal_entries_source ON journal_entries(company_id,source_type,source_id)',
  'CREATE INDEX idx_journal_entries_reversal ON journal_entries(reversal_of)',
  r'''CREATE TRIGGER journal_line_account_scope
    BEFORE INSERT ON journal_lines
    WHEN NOT EXISTS (
      SELECT 1 FROM journal_entries e
      JOIN accounting_accounts a ON a.company_id = e.company_id
      WHERE e.id = NEW.entry_id AND a.id = NEW.account_id
    )
    BEGIN SELECT RAISE(ABORT,'journal line account scope mismatch'); END''',
  r'''CREATE TRIGGER journal_entry_balance_guard
    BEFORE UPDATE OF status ON journal_entries
    WHEN NEW.status = 'POSTED' AND (
      COALESCE((SELECT SUM(debit_rial) FROM journal_lines WHERE entry_id = NEW.id),0) = 0
      OR COALESCE((SELECT SUM(debit_rial) FROM journal_lines WHERE entry_id = NEW.id),0)
       != COALESCE((SELECT SUM(credit_rial) FROM journal_lines WHERE entry_id = NEW.id),0)
    )
    BEGIN SELECT RAISE(ABORT,'journal entry is not balanced'); END''',
  r'''CREATE TRIGGER journal_entry_posted_immutable
    BEFORE UPDATE ON journal_entries
    WHEN OLD.status = 'POSTED'
    BEGIN SELECT RAISE(ABORT,'posted journal entry is immutable'); END''',
  r'''CREATE TRIGGER journal_entry_manual_delete_guard
    BEFORE DELETE ON journal_entries
    WHEN OLD.status = 'POSTED'
      AND OLD.source_type IN ('MANUAL','REVERSAL')
    BEGIN SELECT RAISE(ABORT,'posted manual entry is immutable; use a reversing entry'); END''',
  r'''CREATE TRIGGER journal_entry_source_scope
    BEFORE INSERT ON journal_entries
    WHEN NEW.contract_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'journal contract scope mismatch'); END''',
  r'''CREATE TRIGGER journal_entry_closed_period_guard
    BEFORE INSERT ON journal_entries
    WHEN NEW.source_type != 'PERIOD_CLOSE' AND EXISTS (
      SELECT 1 FROM fiscal_periods p
      WHERE p.company_id = NEW.company_id AND p.status = 'CLOSED'
        AND NEW.entry_date BETWEEN p.start_date AND p.end_date
    )
    BEGIN SELECT RAISE(ABORT,'accounting period is closed'); END''',
];

Future<void> upgradeContractingV17Database(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 17 && newVersion >= 17) {
    for (final sql in contractingV17Sql) {
      await db.execute(sql);
    }
  }
}
