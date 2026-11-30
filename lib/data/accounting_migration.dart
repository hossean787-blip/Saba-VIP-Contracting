import 'package:sqflite/sqflite.dart';

/// v9 -> v10: real double-entry general ledger.
///
/// Journal entries are tied to source documents (expense, payment, receipt,
/// approved statement) or to a manual entry. Posted entries are immutable;
/// automatic projections may be rebuilt from their source documents.
const accountingV10Sql = <String>[
  r'''CREATE TABLE accounting_accounts (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL CHECK(length(code) BETWEEN 3 AND 20),
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 120),
    level TEXT NOT NULL CHECK(level IN ('GROUP','COLLECTIVE','LEDGER','DETAIL')),
    parent_id INTEGER REFERENCES accounting_accounts(id) ON DELETE RESTRICT,
    account_type TEXT NOT NULL
      CHECK(account_type IN ('ASSET','LIABILITY','EQUITY','REVENUE','EXPENSE')),
    is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, code)
  )''',
  'CREATE INDEX idx_accounting_accounts_company ON accounting_accounts(company_id,code)',
  r'''CREATE TRIGGER accounting_account_parent_scope
    BEFORE INSERT ON accounting_accounts
    WHEN NEW.parent_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM accounting_accounts p
      WHERE p.id = NEW.parent_id AND p.company_id = NEW.company_id
        AND p.account_type = NEW.account_type
    )
    BEGIN SELECT RAISE(ABORT,'account parent scope mismatch'); END''',
  r'''CREATE TABLE journal_entries (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    entry_no INTEGER NOT NULL CHECK(entry_no > 0),
    entry_date TEXT NOT NULL,
    description TEXT NOT NULL CHECK(length(trim(description)) BETWEEN 3 AND 300),
    source_type TEXT NOT NULL
      CHECK(source_type IN ('MANUAL','EXPENSE','PAYMENT','RECEIPT','STATEMENT')),
    source_id INTEGER,
    status TEXT NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','POSTED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, entry_no),
    UNIQUE(source_type, source_id)
  )''',
  'CREATE INDEX idx_journal_entries_company ON journal_entries(company_id,entry_date,entry_no)',
  r'''CREATE TABLE journal_lines (
    id INTEGER PRIMARY KEY,
    entry_id INTEGER NOT NULL REFERENCES journal_entries(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounting_accounts(id) ON DELETE RESTRICT,
    description TEXT CHECK(description IS NULL OR length(description) <= 200),
    debit_rial INTEGER NOT NULL DEFAULT 0 CHECK(debit_rial >= 0),
    credit_rial INTEGER NOT NULL DEFAULT 0 CHECK(credit_rial >= 0),
    CHECK((debit_rial > 0 AND credit_rial = 0)
       OR (credit_rial > 0 AND debit_rial = 0))
  )''',
  'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)',
  'CREATE INDEX idx_journal_lines_account ON journal_lines(account_id)',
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
    WHEN OLD.status = 'POSTED' AND OLD.source_type = 'MANUAL'
    BEGIN SELECT RAISE(ABORT,'manual posted entry is immutable; use a reversing entry'); END''',
  r'''CREATE TRIGGER journal_entry_source_scope
    BEFORE INSERT ON journal_entries
    WHEN NEW.contract_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'journal contract scope mismatch'); END''',
];

Future<void> upgradeAccountingDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 10 && newVersion >= 10) {
    for (final sql in accountingV10Sql) {
      await db.execute(sql);
    }
  }
}
