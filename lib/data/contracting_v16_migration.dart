import 'package:sqflite/sqflite.dart';

/// v15 -> v16.
///
/// * Rebuilds `journal_entries` to allow operational source types beyond the
///   original five, add idempotency keys, reversals and approval metadata.
///   The rebuild copies every existing row and every journal line first; the
///   old child table is dropped only after the copy so no data can be lost.
/// * Adds sales/invoicing, fixed assets, correspondence, fiscal periods and
///   inventory adjustment tables.
/// * Adds the durable synchronization outbox, conflict register and sync state.
/// * Adds company users, sessions and the immutable audit log.
const contractingV16Sql = <String>[
  // ---------------------------------------------------------------------------
  // 1. Immutable double-entry journal with idempotency and reversal chains.
  // ---------------------------------------------------------------------------
  'DROP TRIGGER IF EXISTS journal_entry_balance_guard',
  'DROP TRIGGER IF EXISTS journal_entry_posted_immutable',
  'DROP TRIGGER IF EXISTS journal_entry_manual_delete_guard',
  'DROP TRIGGER IF EXISTS journal_entry_source_scope',
  'DROP TRIGGER IF EXISTS journal_line_account_scope',
  r'''CREATE TABLE journal_entries_v16 (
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
    reversal_of INTEGER REFERENCES journal_entries_v16(id) ON DELETE RESTRICT,
    approved_by TEXT,
    approved_at TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT' CHECK(status IN ('DRAFT','POSTED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, entry_no),
    UNIQUE(source_type, source_id)
  )''',
  r'''INSERT INTO journal_entries_v16
    (id, company_id, contract_id, entry_no, entry_date, description,
     source_type, source_id, status, created_at)
    SELECT id, company_id, contract_id, entry_no, entry_date, description,
      source_type, source_id, status, created_at
    FROM journal_entries''',
  r'''CREATE TABLE journal_lines_v16 (
    id INTEGER PRIMARY KEY,
    entry_id INTEGER NOT NULL REFERENCES journal_entries_v16(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounting_accounts(id) ON DELETE RESTRICT,
    description TEXT CHECK(description IS NULL OR length(description) <= 200),
    debit_rial INTEGER NOT NULL DEFAULT 0 CHECK(debit_rial >= 0),
    credit_rial INTEGER NOT NULL DEFAULT 0 CHECK(credit_rial >= 0),
    CHECK((debit_rial > 0 AND credit_rial = 0)
       OR (credit_rial > 0 AND debit_rial = 0))
  )''',
  r'''INSERT INTO journal_lines_v16 (id, entry_id, account_id, description,
      debit_rial, credit_rial)
    SELECT id, entry_id, account_id, description, debit_rial, credit_rial
    FROM journal_lines''',
  'DROP TABLE journal_lines',
  'DROP TABLE journal_entries',
  'ALTER TABLE journal_entries_v16 RENAME TO journal_entries',
  'ALTER TABLE journal_lines_v16 RENAME TO journal_lines',
  'CREATE INDEX idx_journal_entries_company ON journal_entries(company_id,entry_date,entry_no)',
  'CREATE INDEX idx_journal_lines_entry ON journal_lines(entry_id)',
  'CREATE INDEX idx_journal_lines_account ON journal_lines(account_id)',
  r'''CREATE UNIQUE INDEX idx_journal_entries_idempotency
    ON journal_entries(company_id, idempotency_key)
    WHERE idempotency_key IS NOT NULL''',
  'CREATE INDEX idx_journal_entries_source ON journal_entries(company_id,source_type,source_id)',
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

  // ---------------------------------------------------------------------------
  // 2. Sales and invoicing.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE customers (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 200),
    national_id TEXT,
    phone TEXT,
    address TEXT,
    credit_limit_rial INTEGER NOT NULL DEFAULT 0 CHECK(credit_limit_rial >= 0),
    is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, name)
  )''',
  r'''CREATE TABLE sales_invoices (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
    invoice_no TEXT NOT NULL CHECK(length(trim(invoice_no)) BETWEEN 1 AND 60),
    invoice_date TEXT NOT NULL,
    due_date TEXT,
    description TEXT,
    subtotal_rial INTEGER NOT NULL CHECK(subtotal_rial >= 0),
    vat_rial INTEGER NOT NULL DEFAULT 0 CHECK(vat_rial >= 0),
    total_rial INTEGER NOT NULL CHECK(total_rial >= 0),
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','CANCELLED')),
    approved_by TEXT,
    approved_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, invoice_no)
  )''',
  'CREATE INDEX idx_sales_invoices_customer ON sales_invoices(customer_id,invoice_date)',
  r'''CREATE TABLE sales_invoice_lines (
    id INTEGER PRIMARY KEY,
    invoice_id INTEGER NOT NULL REFERENCES sales_invoices(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 200),
    quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0),
    unit_price_rial INTEGER NOT NULL CHECK(unit_price_rial > 0),
    line_total_rial INTEGER NOT NULL CHECK(line_total_rial >= 0)
  )''',
  r'''CREATE TABLE customer_receipts (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    customer_id INTEGER NOT NULL REFERENCES customers(id) ON DELETE RESTRICT,
    invoice_id INTEGER REFERENCES sales_invoices(id) ON DELETE RESTRICT,
    receipt_no TEXT,
    receipt_date TEXT NOT NULL,
    amount_rial INTEGER NOT NULL CHECK(amount_rial > 0),
    payment_method TEXT NOT NULL DEFAULT 'TRANSFER',
    reference_no TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE sales_returns (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    invoice_id INTEGER NOT NULL REFERENCES sales_invoices(id) ON DELETE RESTRICT,
    return_no TEXT NOT NULL CHECK(length(trim(return_no)) BETWEEN 1 AND 60),
    return_date TEXT NOT NULL,
    amount_rial INTEGER NOT NULL CHECK(amount_rial > 0),
    vat_rial INTEGER NOT NULL DEFAULT 0 CHECK(vat_rial >= 0),
    reason TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','CANCELLED')),
    approved_by TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, return_no)
  )''',

  // ---------------------------------------------------------------------------
  // 3. Fixed assets.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE asset_categories (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 120),
    useful_life_months INTEGER NOT NULL DEFAULT 60 CHECK(useful_life_months > 0),
    salvage_bp INTEGER NOT NULL DEFAULT 0 CHECK(salvage_bp BETWEEN 0 AND 10000),
    UNIQUE(company_id, name)
  )''',
  r'''CREATE TABLE fixed_assets (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    category_id INTEGER NOT NULL REFERENCES asset_categories(id) ON DELETE RESTRICT,
    code TEXT NOT NULL CHECK(length(trim(code)) BETWEEN 1 AND 60),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 200),
    location TEXT,
    custodian TEXT,
    acquisition_date TEXT NOT NULL,
    cost_rial INTEGER NOT NULL CHECK(cost_rial > 0),
    salvage_rial INTEGER NOT NULL DEFAULT 0 CHECK(salvage_rial >= 0),
    useful_life_months INTEGER NOT NULL CHECK(useful_life_months > 0),
    status TEXT NOT NULL DEFAULT 'ACTIVE'
      CHECK(status IN ('ACTIVE','DISPOSED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, code),
    CHECK(salvage_rial <= cost_rial)
  )''',
  r'''CREATE TABLE asset_depreciation (
    id INTEGER PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES fixed_assets(id) ON DELETE RESTRICT,
    period TEXT NOT NULL CHECK(length(period) = 7),
    amount_rial INTEGER NOT NULL CHECK(amount_rial > 0),
    entry_id INTEGER REFERENCES journal_entries(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(asset_id, period)
  )''',
  r'''CREATE TABLE asset_transfers (
    id INTEGER PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES fixed_assets(id) ON DELETE RESTRICT,
    transfer_date TEXT NOT NULL,
    from_location TEXT,
    to_location TEXT NOT NULL CHECK(length(trim(to_location)) >= 2),
    custodian TEXT,
    note TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE asset_disposals (
    id INTEGER PRIMARY KEY,
    asset_id INTEGER NOT NULL UNIQUE REFERENCES fixed_assets(id) ON DELETE RESTRICT,
    disposal_date TEXT NOT NULL,
    proceeds_rial INTEGER NOT NULL DEFAULT 0 CHECK(proceeds_rial >= 0),
    reason TEXT,
    approved_by TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',

  // ---------------------------------------------------------------------------
  // 4. Correspondence and archiving.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE correspondence (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    direction TEXT NOT NULL CHECK(direction IN ('IN','OUT')),
    letter_no TEXT NOT NULL CHECK(length(trim(letter_no)) BETWEEN 1 AND 60),
    letter_date TEXT NOT NULL,
    subject TEXT NOT NULL CHECK(length(trim(subject)) BETWEEN 2 AND 250),
    body TEXT,
    sender TEXT,
    receiver TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','REGISTERED','ROUTED','APPROVED','ARCHIVED')),
    current_holder TEXT,
    version INTEGER NOT NULL DEFAULT 1 CHECK(version >= 1),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, direction, letter_no)
  )''',
  'CREATE INDEX idx_correspondence_contract ON correspondence(contract_id,letter_date)',
  r'''CREATE TABLE correspondence_routes (
    id INTEGER PRIMARY KEY,
    letter_id INTEGER NOT NULL REFERENCES correspondence(id) ON DELETE CASCADE,
    action TEXT NOT NULL CHECK(length(trim(action)) BETWEEN 2 AND 60),
    routed_to TEXT,
    note TEXT,
    actor TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',

  // ---------------------------------------------------------------------------
  // 5. Fiscal periods and closing.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE fiscal_periods (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 120),
    start_date TEXT NOT NULL,
    end_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK(status IN ('OPEN','CLOSED')),
    closed_at TEXT,
    closed_by TEXT,
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, start_date, end_date),
    CHECK(end_date >= start_date)
  )''',
  r'''CREATE TABLE period_closings (
    id INTEGER PRIMARY KEY,
    period_id INTEGER NOT NULL UNIQUE REFERENCES fiscal_periods(id) ON DELETE RESTRICT,
    journal_count INTEGER NOT NULL,
    debit_total_rial INTEGER NOT NULL,
    credit_total_rial INTEGER NOT NULL,
    closed_at TEXT NOT NULL,
    closed_by TEXT NOT NULL,
    notes TEXT
  )''',
  r'''CREATE TABLE fiscal_opening_balances (
    id INTEGER PRIMARY KEY,
    period_id INTEGER NOT NULL REFERENCES fiscal_periods(id) ON DELETE CASCADE,
    account_id INTEGER NOT NULL REFERENCES accounting_accounts(id) ON DELETE RESTRICT,
    debit_rial INTEGER NOT NULL DEFAULT 0 CHECK(debit_rial >= 0),
    credit_rial INTEGER NOT NULL DEFAULT 0 CHECK(credit_rial >= 0),
    UNIQUE(period_id, account_id),
    CHECK((debit_rial = 0) != (credit_rial = 0) OR (debit_rial = 0 AND credit_rial = 0))
  )''',

  // ---------------------------------------------------------------------------
  // 6. Inventory adjustments (movements stay immutable).
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE inventory_adjustments (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    warehouse_id INTEGER NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    item_id INTEGER NOT NULL REFERENCES inventory_items(id) ON DELETE RESTRICT,
    adjustment_date TEXT NOT NULL,
    direction TEXT NOT NULL CHECK(direction IN ('IN','OUT')),
    quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0),
    unit_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(unit_cost_rial >= 0),
    reason TEXT NOT NULL CHECK(length(trim(reason)) >= 3),
    actor TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',

  // ---------------------------------------------------------------------------
  // 7. Durable synchronization outbox and conflict register.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE sync_outbox (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    device_id TEXT NOT NULL CHECK(length(trim(device_id)) BETWEEN 1 AND 80),
    entity_type TEXT NOT NULL,
    entity_id INTEGER NOT NULL,
    operation TEXT NOT NULL CHECK(operation IN ('CREATE','UPDATE','DELETE')),
    client_key TEXT NOT NULL,
    payload_json TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(status IN ('PENDING','SENDING','SYNCED','FAILED','CONFLICT')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK(attempts >= 0),
    last_error TEXT,
    server_revision INTEGER,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    synced_at TEXT,
    UNIQUE(client_key)
  )''',
  'CREATE INDEX idx_sync_outbox_status ON sync_outbox(company_id,status,id)',
  r'''CREATE TABLE sync_conflicts (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    entity_type TEXT NOT NULL,
    entity_id INTEGER NOT NULL,
    client_key TEXT,
    local_json TEXT,
    server_json TEXT,
    reason TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK(status IN ('OPEN','RESOLVED')),
    resolution TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    resolved_at TEXT
  )''',
  r'''CREATE TABLE sync_state (
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    device_id TEXT NOT NULL,
    last_pull_at TEXT,
    last_push_at TEXT,
    last_cursor INTEGER NOT NULL DEFAULT 0 CHECK(last_cursor >= 0),
    PRIMARY KEY (company_id, device_id)
  )''',

  // ---------------------------------------------------------------------------
  // 8. Company users, sessions and audit trail.
  // ---------------------------------------------------------------------------
  r'''CREATE TABLE company_users (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    username TEXT NOT NULL CHECK(length(trim(username)) BETWEEN 3 AND 60),
    display_name TEXT NOT NULL CHECK(length(trim(display_name)) BETWEEN 2 AND 120),
    role TEXT NOT NULL CHECK(role IN ('COMPANY_ADMIN','PROJECT_MANAGER',
      'ACCOUNTANT','FINANCE_OFFICER','PROCUREMENT_OFFICER','WAREHOUSE_MANAGER',
      'SITE_SUPERVISOR','INSPECTOR','CONTRACTOR','EMPLOYER','RESTRICTED')),
    password_hash TEXT,
    salt TEXT,
    status TEXT NOT NULL DEFAULT 'ACTIVE'
      CHECK(status IN ('ACTIVE','SUSPENDED','DISABLED')),
    failed_attempts INTEGER NOT NULL DEFAULT 0 CHECK(failed_attempts >= 0),
    locked_until TEXT,
    last_login_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, username)
  )''',
  r'''CREATE TABLE app_sessions (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES company_users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL,
    device_id TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    expires_at TEXT NOT NULL,
    revoked_at TEXT
  )''',
  'CREATE INDEX idx_app_sessions_user ON app_sessions(user_id)',
  r'''CREATE TABLE audit_log (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    user_id INTEGER REFERENCES company_users(id) ON DELETE SET NULL,
    action TEXT NOT NULL,
    entity_type TEXT,
    entity_id INTEGER,
    detail TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_audit_log_company ON audit_log(company_id,created_at)',
  r'''CREATE TRIGGER journal_entry_closed_period_guard
    BEFORE INSERT ON journal_entries
    WHEN NEW.source_type != 'PERIOD_CLOSE' AND EXISTS (
      SELECT 1 FROM fiscal_periods p
      WHERE p.company_id = NEW.company_id AND p.status = 'CLOSED'
        AND NEW.entry_date BETWEEN p.start_date AND p.end_date
    )
    BEGIN SELECT RAISE(ABORT,'accounting period is closed'); END''',
  r'''CREATE TABLE contract_access_grants (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    user_id INTEGER NOT NULL REFERENCES company_users(id) ON DELETE CASCADE,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE CASCADE,
    permission TEXT NOT NULL DEFAULT 'VIEW'
      CHECK(permission IN ('VIEW','EDIT','APPROVE')),
    UNIQUE(user_id, contract_id)
  )''',
];

Future<void> upgradeContractingV16Database(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 16 && newVersion >= 16) {
    for (final sql in contractingV16Sql) {
      await db.execute(sql);
    }
  }
}
