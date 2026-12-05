import 'package:sqflite/sqflite.dart';

import 'budget_migration.dart';
import 'portal_field_migration.dart';

/// v14 -> v15: insurance / social-security clearance, contract closeout,
/// retentions, final statements, payroll and database-backed HSE records.
///
/// Legal rates are intentionally NOT seeded. They must be entered with an
/// explicit source reference and effective date; the calculation engine fails
/// closed when no applicable rate exists.
const contractingV15Sql = <String>[
  r'''CREATE TABLE insurance_profiles (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL UNIQUE REFERENCES contracts(id) ON DELETE RESTRICT,
    case_no TEXT,
    workshop_code TEXT,
    branch_name TEXT,
    contract_type TEXT,
    execution_category TEXT,
    insurance_status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(insurance_status IN ('DRAFT','ACTIVE','SUSPENDED','CLOSED')),
    responsible_name TEXT,
    employer_materials_rial INTEGER NOT NULL DEFAULT 0
      CHECK(employer_materials_rial >= 0),
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER insurance_profile_scope BEFORE INSERT ON insurance_profiles
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'insurance profile scope mismatch'); END''',
  r'''CREATE TABLE insurance_rates (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL CHECK(length(trim(code)) BETWEEN 2 AND 40),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 200),
    rate_bp INTEGER NOT NULL CHECK(rate_bp BETWEEN 0 AND 10000),
    base_mode TEXT NOT NULL DEFAULT 'GROSS'
      CHECK(base_mode IN ('GROSS','GROSS_MINUS_MATERIALS','LABOR')),
    effective_from TEXT NOT NULL,
    effective_to TEXT,
    source_ref TEXT NOT NULL CHECK(length(trim(source_ref)) >= 3),
    version INTEGER NOT NULL DEFAULT 1 CHECK(version >= 1),
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, code, version),
    CHECK(effective_to IS NULL OR effective_to >= effective_from)
  )''',
  r'''CREATE INDEX idx_insurance_rates_window
    ON insurance_rates(company_id, code, effective_from, effective_to)''',
  r'''CREATE TABLE insurance_personnel (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    full_name TEXT NOT NULL CHECK(length(trim(full_name)) BETWEEN 2 AND 200),
    national_id TEXT,
    insurance_no TEXT,
    job_title TEXT,
    monthly_wage_rial INTEGER NOT NULL DEFAULT 0 CHECK(monthly_wage_rial >= 0),
    work_days INTEGER NOT NULL DEFAULT 0 CHECK(work_days BETWEEN 0 AND 31),
    insurance_status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(insurance_status IN ('DRAFT','SUBMITTED','PAID','CORRECTED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER insurance_personnel_scope BEFORE INSERT ON insurance_personnel
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'insurance personnel scope mismatch'); END''',
  r'''CREATE TABLE insurance_clearance_requests (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    request_no TEXT NOT NULL CHECK(length(trim(request_no)) BETWEEN 1 AND 60),
    request_date TEXT NOT NULL,
    tracking_no TEXT,
    branch_name TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','READY','SUBMITTED','UNDER_REVIEW',
        'DOCUMENT_REQUIRED','DEBT_ANNOUNCED','OBJECTED','APPROVED',
        'CERTIFICATE_ISSUED','CLOSED')),
    responsible_name TEXT,
    due_date TEXT,
    assessed_rial INTEGER NOT NULL DEFAULT 0 CHECK(assessed_rial >= 0),
    paid_rial INTEGER NOT NULL DEFAULT 0 CHECK(paid_rial >= 0),
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, request_no)
  )''',
  r'''CREATE TRIGGER clearance_scope BEFORE INSERT ON insurance_clearance_requests
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'clearance scope mismatch'); END''',
  r'''CREATE TABLE insurance_clearance_events (
    id INTEGER PRIMARY KEY,
    request_id INTEGER NOT NULL REFERENCES insurance_clearance_requests(id) ON DELETE CASCADE,
    event_date TEXT NOT NULL,
    from_status TEXT,
    to_status TEXT NOT NULL,
    note TEXT,
    actor TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE insurance_certificates (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    request_id INTEGER REFERENCES insurance_clearance_requests(id) ON DELETE RESTRICT,
    certificate_no TEXT NOT NULL CHECK(length(trim(certificate_no)) BETWEEN 1 AND 80),
    issue_date TEXT NOT NULL,
    valid_until TEXT,
    base_rial INTEGER NOT NULL DEFAULT 0 CHECK(base_rial >= 0),
    debt_rial INTEGER NOT NULL DEFAULT 0 CHECK(debt_rial >= 0),
    paid_rial INTEGER NOT NULL DEFAULT 0 CHECK(paid_rial >= 0),
    receipt_no TEXT,
    branch_name TEXT,
    file_sha256 TEXT CHECK(file_sha256 IS NULL OR length(file_sha256) = 64),
    verification_status TEXT NOT NULL DEFAULT 'UNVERIFIED'
      CHECK(verification_status IN ('UNVERIFIED','VERIFIED','REJECTED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, certificate_no)
  )''',
  r'''CREATE TRIGGER certificate_scope BEFORE INSERT ON insurance_certificates
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'certificate scope mismatch'); END''',
  r'''CREATE TABLE contract_closeout_stages (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    stage TEXT NOT NULL CHECK(stage IN (
      'PHYSICAL_COMPLETION','INITIAL_INSPECTION','TEMPORARY_HANDOVER',
      'DEFECTS_IDENTIFIED','DEFECTS_CORRECTED','WARRANTY_PERIOD',
      'FINAL_INSPECTION','PERMANENT_HANDOVER','FINAL_CLOSURE')),
    stage_date TEXT,
    responsible_name TEXT,
    status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(status IN ('PENDING','IN_PROGRESS','DONE','REJECTED')),
    notes TEXT,
    approved_by TEXT,
    approved_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(contract_id, stage)
  )''',
  r'''CREATE TRIGGER closeout_stage_scope BEFORE INSERT ON contract_closeout_stages
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'closeout stage scope mismatch'); END''',
  r'''CREATE TABLE final_statements (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    statement_no TEXT NOT NULL CHECK(length(trim(statement_no)) BETWEEN 1 AND 60),
    statement_date TEXT NOT NULL,
    gross_rial INTEGER NOT NULL DEFAULT 0 CHECK(gross_rial >= 0),
    previous_statements_rial INTEGER NOT NULL DEFAULT 0
      CHECK(previous_statements_rial >= 0),
    variations_rial INTEGER NOT NULL DEFAULT 0,
    deductions_rial INTEGER NOT NULL DEFAULT 0 CHECK(deductions_rial >= 0),
    net_payable_rial INTEGER NOT NULL DEFAULT 0,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','REJECTED')),
    approved_by TEXT,
    approved_at TEXT,
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, statement_no)
  )''',
  r'''CREATE TRIGGER final_statement_scope BEFORE INSERT ON final_statements
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'final statement scope mismatch'); END''',
  r'''CREATE TABLE final_statement_lines (
    id INTEGER PRIMARY KEY,
    statement_id INTEGER NOT NULL REFERENCES final_statements(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    kind TEXT NOT NULL CHECK(kind IN ('WORK','VARIATION','DEDUCTION','CLAIM')),
    amount_rial INTEGER NOT NULL CHECK(amount_rial >= 0),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE contract_retentions (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    kind TEXT NOT NULL CHECK(kind IN (
      'SOCIAL_SECURITY','GOOD_PERFORMANCE','CONTRACTUAL',
      'BANK_GUARANTEE','OTHER')),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 200),
    original_rial INTEGER NOT NULL CHECK(original_rial >= 0),
    retained_rial INTEGER NOT NULL CHECK(retained_rial >= 0),
    released_rial INTEGER NOT NULL DEFAULT 0 CHECK(released_rial >= 0),
    release_condition TEXT,
    expected_release_date TEXT,
    actual_release_date TEXT,
    status TEXT NOT NULL DEFAULT 'HELD'
      CHECK(status IN ('HELD','PARTIALLY_RELEASED','RELEASED','FORFEITED')),
    approval_ref TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    CHECK(released_rial <= retained_rial)
  )''',
  r'''CREATE TABLE retention_releases (
    id INTEGER PRIMARY KEY,
    retention_id INTEGER NOT NULL REFERENCES contract_retentions(id) ON DELETE CASCADE,
    release_date TEXT NOT NULL,
    amount_rial INTEGER NOT NULL CHECK(amount_rial > 0),
    reason TEXT,
    approved_by TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER retention_release_guard BEFORE INSERT ON retention_releases
  WHEN NEW.amount_rial > (
    SELECT retained_rial - released_rial FROM contract_retentions
    WHERE id = NEW.retention_id)
  BEGIN SELECT RAISE(ABORT,'retention release exceeds held balance'); END''',
  r'''CREATE TABLE employees (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    full_name TEXT NOT NULL CHECK(length(trim(full_name)) BETWEEN 2 AND 200),
    national_id TEXT,
    insurance_no TEXT,
    job_title TEXT,
    department TEXT,
    hire_date TEXT,
    base_salary_rial INTEGER NOT NULL DEFAULT 0 CHECK(base_salary_rial >= 0),
    status TEXT NOT NULL DEFAULT 'ACTIVE'
      CHECK(status IN ('ACTIVE','SUSPENDED','TERMINATED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, national_id)
  )''',
  r'''CREATE TABLE payroll_runs (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    period TEXT NOT NULL CHECK(length(period) = 7),
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','PAID')),
    total_gross_rial INTEGER NOT NULL DEFAULT 0,
    total_deductions_rial INTEGER NOT NULL DEFAULT 0,
    total_net_rial INTEGER NOT NULL DEFAULT 0,
    approved_by TEXT,
    approved_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, period)
  )''',
  r'''CREATE TABLE payroll_lines (
    id INTEGER PRIMARY KEY,
    run_id INTEGER NOT NULL REFERENCES payroll_runs(id) ON DELETE CASCADE,
    employee_id INTEGER NOT NULL REFERENCES employees(id) ON DELETE RESTRICT,
    gross_rial INTEGER NOT NULL CHECK(gross_rial >= 0),
    insurance_employee_rial INTEGER NOT NULL DEFAULT 0
      CHECK(insurance_employee_rial >= 0),
    tax_rial INTEGER NOT NULL DEFAULT 0 CHECK(tax_rial >= 0),
    other_deductions_rial INTEGER NOT NULL DEFAULT 0
      CHECK(other_deductions_rial >= 0),
    net_rial INTEGER NOT NULL CHECK(net_rial >= 0),
    UNIQUE(run_id, employee_id)
  )''',
  r'''CREATE TABLE hse_incidents (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    incident_date TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN (
      'INCIDENT','NEAR_MISS','UNSAFE_ACT','UNSAFE_CONDITION',
      'INSPECTION','RISK_ASSESSMENT')),
    severity TEXT NOT NULL DEFAULT 'MEDIUM'
      CHECK(severity IN ('LOW','MEDIUM','HIGH','CRITICAL')),
    description TEXT NOT NULL CHECK(length(trim(description)) >= 3),
    location TEXT,
    responsible_name TEXT,
    corrective_action TEXT,
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','IN_PROGRESS','CLOSED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER hse_incident_scope BEFORE INSERT ON hse_incidents
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c WHERE c.id = NEW.contract_id
      AND c.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'hse incident scope mismatch'); END''',
  r'''CREATE TABLE purchase_requests (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    warehouse_id INTEGER NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    request_no TEXT NOT NULL CHECK(length(trim(request_no)) BETWEEN 1 AND 60),
    request_date TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','ORDERED','CANCELLED')),
    memo TEXT,
    purchase_order_id INTEGER REFERENCES purchase_orders(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, request_no)
  )''',
  r'''CREATE TABLE purchase_request_lines (
    id INTEGER PRIMARY KEY,
    request_id INTEGER NOT NULL REFERENCES purchase_requests(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES inventory_items(id) ON DELETE RESTRICT,
    quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0),
    UNIQUE(request_id, item_id)
  )''',
  r'''CREATE TRIGGER purchase_request_scope BEFORE INSERT ON purchase_requests
  WHEN NOT EXISTS (
    SELECT 1 FROM contracts c
    JOIN warehouses w ON w.id = NEW.warehouse_id
    WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
      AND w.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'purchase request scope mismatch'); END''',
  r'''CREATE TRIGGER purchase_request_line_guard BEFORE INSERT ON purchase_request_lines
  WHEN NOT EXISTS (
    SELECT 1 FROM purchase_requests r
    JOIN inventory_items i ON i.id = NEW.item_id
    WHERE r.id = NEW.request_id AND r.status = 'DRAFT'
      AND i.company_id = r.company_id)
  BEGIN SELECT RAISE(ABORT,'purchase request line rejected'); END''',
  r'''CREATE TRIGGER purchase_request_status_guard
  BEFORE UPDATE OF status ON purchase_requests
  WHEN NOT ((OLD.status='DRAFT' AND NEW.status IN ('APPROVED','CANCELLED'))
    OR (OLD.status='APPROVED' AND NEW.status IN ('ORDERED','CANCELLED')))
  BEGIN SELECT RAISE(ABORT,'invalid purchase request transition'); END''',
];

Future<void> upgradeContractingV15Database(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 15 && newVersion >= 15) {
    // v14 has two independently released feature sets in this repository:
    // portal/field and budget control. A user may have only one of them, so
    // repair the missing set before creating v15 tables.
    await _ensureV14FeatureTables(db);
    for (final sql in contractingV15Sql) {
      await db.execute(sql);
    }
  }
}

Future<void> _ensureV14FeatureTables(Database db) async {
  final portal = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='portal_users'");
  if (portal.isEmpty) {
    for (final sql in portalFieldV14Sql) {
      await db.execute(sql);
    }
  }
  final budget = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='contract_budgets'");
  if (budget.isEmpty) {
    for (final sql in budgetV14Sql) {
      await db.execute(sql);
    }
  }
}
