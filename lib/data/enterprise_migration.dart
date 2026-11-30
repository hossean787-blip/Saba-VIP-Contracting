import 'package:sqflite/sqflite.dart';

/// v12 -> v13: enterprise modules that work fully offline.
///
/// Tenders, CRM, risk register, legal cases, fleet usage, foreign-currency
/// contracts and a multi-step internal approval workflow all share the same
/// SQLite file as the accounting core, so existing encrypted backups contain
/// them without a new archive format.
const enterpriseV13Sql = <String>[
  r'''CREATE TABLE currencies (
    code TEXT PRIMARY KEY CHECK(length(code) = 3),
    name TEXT NOT NULL,
    decimals INTEGER NOT NULL DEFAULT 2 CHECK(decimals BETWEEN 0 AND 4)
  )''',
  r'''CREATE TABLE fx_rates (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    currency_code TEXT NOT NULL REFERENCES currencies(code) ON DELETE RESTRICT,
    rate_date TEXT NOT NULL,
    rate_rial INTEGER NOT NULL CHECK(rate_rial > 0),
    source TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, currency_code, rate_date)
  )''',
  r'''CREATE TABLE contract_currencies (
    contract_id INTEGER PRIMARY KEY REFERENCES contracts(id) ON DELETE RESTRICT,
    currency_code TEXT NOT NULL REFERENCES currencies(code) ON DELETE RESTRICT,
    foreign_amount_minor INTEGER NOT NULL CHECK(foreign_amount_minor > 0),
    booking_rate_rial INTEGER NOT NULL CHECK(booking_rate_rial > 0),
    booking_date TEXT NOT NULL,
    source TEXT
  )''',
  r'''CREATE TABLE tender_opportunities (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    tender_no TEXT NOT NULL CHECK(length(trim(tender_no)) BETWEEN 1 AND 60),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    client_name TEXT NOT NULL CHECK(length(trim(client_name)) BETWEEN 2 AND 250),
    submission_deadline TEXT NOT NULL,
    estimated_cost_rial INTEGER NOT NULL CHECK(estimated_cost_rial > 0),
    bid_price_rial INTEGER NOT NULL CHECK(bid_price_rial > 0),
    guarantee_amount_rial INTEGER NOT NULL DEFAULT 0
      CHECK(guarantee_amount_rial >= 0),
    guarantee_expiry TEXT,
    risk_score INTEGER NOT NULL DEFAULT 0 CHECK(risk_score BETWEEN 0 AND 100),
    risk_notes TEXT,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','SUBMITTED','WON','LOST','CANCELLED')),
    submitted_at TEXT,
    result_reason TEXT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, tender_no),
    CHECK(status != 'WON' OR contract_id IS NOT NULL)
  )''',
  'CREATE INDEX idx_tender_company ON tender_opportunities(company_id,submission_deadline)',
  r'''CREATE TRIGGER tender_status_guard
    BEFORE UPDATE OF status ON tender_opportunities
    WHEN NOT ((OLD.status='DRAFT' AND NEW.status IN ('SUBMITTED','CANCELLED'))
           OR (OLD.status='SUBMITTED' AND NEW.status IN ('WON','LOST','CANCELLED')))
    BEGIN SELECT RAISE(ABORT,'invalid tender transition'); END''',
  r'''CREATE TRIGGER tender_lock_guard
    BEFORE UPDATE ON tender_opportunities
    WHEN OLD.status IN ('WON','LOST','CANCELLED') AND (
         NEW.estimated_cost_rial != OLD.estimated_cost_rial
      OR NEW.bid_price_rial != OLD.bid_price_rial
      OR NEW.tender_no != OLD.tender_no OR NEW.title != OLD.title)
    BEGIN SELECT RAISE(ABORT,'closed tender is immutable'); END''',
  r'''CREATE TRIGGER tender_contract_scope
    BEFORE UPDATE OF contract_id ON tender_opportunities
    WHEN NEW.contract_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'tender contract scope mismatch'); END''',
  r'''CREATE TABLE enterprise_documents (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    entity_type TEXT NOT NULL CHECK(entity_type IN ('tender','legal')),
    entity_id INTEGER NOT NULL,
    file_name TEXT NOT NULL CHECK(length(trim(file_name)) BETWEEN 1 AND 200),
    mime_type TEXT NOT NULL CHECK(length(mime_type) BETWEEN 3 AND 120),
    byte_size INTEGER NOT NULL CHECK(byte_size BETWEEN 1 AND 10485760),
    sha256 TEXT NOT NULL CHECK(length(sha256) = 64),
    content BLOB NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_enterprise_docs_entity ON enterprise_documents(company_id,entity_type,entity_id)',
  r'''CREATE TRIGGER enterprise_document_scope
    BEFORE INSERT ON enterprise_documents
    BEGIN
      SELECT CASE
        WHEN NEW.entity_type='tender' AND NOT EXISTS (
          SELECT 1 FROM tender_opportunities t
          WHERE t.id=NEW.entity_id AND t.company_id=NEW.company_id)
          THEN RAISE(ABORT,'tender document scope mismatch')
        WHEN NEW.entity_type='legal' AND NOT EXISTS (
          SELECT 1 FROM legal_cases l
          WHERE l.id=NEW.entity_id AND l.company_id=NEW.company_id)
          THEN RAISE(ABORT,'legal document scope mismatch')
      END;
      SELECT CASE WHEN NEW.byte_size != length(NEW.content)
        THEN RAISE(ABORT,'enterprise document size mismatch') END;
    END''',
  r'''CREATE TRIGGER enterprise_document_immutable
    BEFORE UPDATE ON enterprise_documents
    BEGIN SELECT RAISE(ABORT,'enterprise document is immutable'); END''',
  r'''CREATE TABLE crm_clients (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 250),
    kind TEXT NOT NULL DEFAULT 'COMPANY'
      CHECK(kind IN ('COMPANY','INDIVIDUAL','GOVERNMENT')),
    phone TEXT,
    email TEXT,
    credit_rating INTEGER NOT NULL DEFAULT 3 CHECK(credit_rating BETWEEN 0 AND 5),
    notes TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, name)
  )''',
  r'''CREATE TABLE crm_interactions (
    id INTEGER PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES crm_clients(id) ON DELETE RESTRICT,
    occurred_on TEXT NOT NULL,
    channel TEXT NOT NULL
      CHECK(channel IN ('CALL','MEETING','EMAIL','COMPLAINT','OTHER')),
    summary TEXT NOT NULL CHECK(length(trim(summary)) BETWEEN 2 AND 500),
    follow_up_on TEXT,
    is_done INTEGER NOT NULL DEFAULT 0 CHECK(is_done IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_crm_followup ON crm_interactions(follow_up_on,is_done)',
  r'''CREATE TABLE crm_opportunities (
    id INTEGER PRIMARY KEY,
    client_id INTEGER NOT NULL REFERENCES crm_clients(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    stage TEXT NOT NULL DEFAULT 'LEAD'
      CHECK(stage IN ('LEAD','QUALIFIED','PROPOSAL','WON','LOST')),
    estimated_value_rial INTEGER NOT NULL CHECK(estimated_value_rial > 0),
    tender_id INTEGER REFERENCES tender_opportunities(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    next_action TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    CHECK(stage != 'WON' OR contract_id IS NOT NULL)
  )''',
  r'''CREATE TRIGGER crm_opportunity_contract_scope
    BEFORE UPDATE OF contract_id ON crm_opportunities
    WHEN NEW.contract_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM contracts c JOIN crm_clients cl ON cl.id=NEW.client_id
      WHERE c.id=NEW.contract_id AND c.company_id=cl.company_id)
    BEGIN SELECT RAISE(ABORT,'opportunity contract scope mismatch'); END''',
  r'''CREATE TABLE risk_register (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    category TEXT NOT NULL
      CHECK(category IN ('FINANCIAL','EXECUTION','LEGAL','TIME','HSE','OTHER')),
    probability INTEGER NOT NULL CHECK(probability BETWEEN 1 AND 5),
    impact INTEGER NOT NULL CHECK(impact BETWEEN 1 AND 5),
    score INTEGER NOT NULL CHECK(score = probability * impact),
    owner TEXT,
    mitigation TEXT,
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','MITIGATED','CLOSED','OCCURRED')),
    actual_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(actual_cost_rial >= 0),
    actual_delay_days INTEGER NOT NULL DEFAULT 0 CHECK(actual_delay_days >= 0),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_risk_company ON risk_register(company_id,score)',
  r'''CREATE TRIGGER risk_contract_scope
    BEFORE INSERT ON risk_register
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id=NEW.contract_id AND c.company_id=NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'risk contract scope mismatch'); END''',
  r'''CREATE TABLE legal_cases (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    kind TEXT NOT NULL
      CHECK(kind IN ('CLAIM','DISPUTE','ARBITRATION','COURT','NOTICE')),
    counterparty TEXT NOT NULL CHECK(length(trim(counterparty)) BETWEEN 2 AND 250),
    amount_claimed_rial INTEGER NOT NULL DEFAULT 0 CHECK(amount_claimed_rial >= 0),
    expected_recovery_rial INTEGER NOT NULL DEFAULT 0
      CHECK(expected_recovery_rial >= 0),
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','IN_PROGRESS','SETTLED','CLOSED')),
    opened_on TEXT NOT NULL,
    deadline_on TEXT,
    description TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_legal_company ON legal_cases(company_id,deadline_on)',
  r'''CREATE TRIGGER legal_contract_scope
    BEFORE INSERT ON legal_cases
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id=NEW.contract_id AND c.company_id=NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'legal contract scope mismatch'); END''',
  r'''CREATE TABLE fleet_assets (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL CHECK(length(trim(code)) BETWEEN 1 AND 40),
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 200),
    kind TEXT NOT NULL CHECK(kind IN ('VEHICLE','MACHINE','EQUIPMENT')),
    ownership TEXT NOT NULL DEFAULT 'OWNED' CHECK(ownership IN ('OWNED','RENTED')),
    hourly_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(hourly_cost_rial >= 0),
    plate_no TEXT,
    status TEXT NOT NULL DEFAULT 'ACTIVE'
      CHECK(status IN ('ACTIVE','MAINTENANCE','INACTIVE')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, code)
  )''',
  r'''CREATE TABLE fleet_usages (
    id INTEGER PRIMARY KEY,
    asset_id INTEGER NOT NULL REFERENCES fleet_assets(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    work_date TEXT NOT NULL,
    hours_milli INTEGER NOT NULL CHECK(hours_milli > 0 AND hours_milli <= 24000),
    fuel_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(fuel_cost_rial >= 0),
    operator TEXT,
    note TEXT,
    expense_id INTEGER REFERENCES expenses(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_fleet_usage_contract ON fleet_usages(contract_id,work_date)',
  r'''CREATE TRIGGER fleet_usage_scope
    BEFORE INSERT ON fleet_usages
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c JOIN fleet_assets a ON a.id=NEW.asset_id
      WHERE c.id=NEW.contract_id AND c.company_id=a.company_id)
    BEGIN SELECT RAISE(ABORT,'fleet usage scope mismatch'); END''',
  r'''CREATE TRIGGER fleet_usage_immutable
    BEFORE UPDATE ON fleet_usages
    BEGIN SELECT RAISE(ABORT,'fleet usage is immutable'); END''',
  r'''CREATE TABLE approval_requests (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER REFERENCES contracts(id) ON DELETE RESTRICT,
    entity_type TEXT NOT NULL
      CHECK(entity_type IN ('contract','expense','statement','tender')),
    entity_id INTEGER NOT NULL,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(status IN ('PENDING','APPROVED','REJECTED')),
    reason TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    decided_at TEXT
  )''',
  'CREATE INDEX idx_approval_company ON approval_requests(company_id,status)',
  r'''CREATE TABLE approval_steps (
    id INTEGER PRIMARY KEY,
    request_id INTEGER NOT NULL REFERENCES approval_requests(id) ON DELETE CASCADE,
    step_no INTEGER NOT NULL CHECK(step_no > 0),
    approver_name TEXT NOT NULL CHECK(length(trim(approver_name)) BETWEEN 2 AND 120),
    substitute_name TEXT,
    status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(status IN ('PENDING','APPROVED','REJECTED')),
    decided_at TEXT,
    note TEXT,
    UNIQUE(request_id, step_no)
  )''',
  r'''CREATE TRIGGER approval_step_order_guard
    BEFORE UPDATE OF status ON approval_steps
    WHEN NEW.status IN ('APPROVED','REJECTED') AND OLD.status = 'PENDING'
      AND EXISTS (
        SELECT 1 FROM approval_steps p
        WHERE p.request_id = OLD.request_id AND p.step_no < OLD.step_no
          AND p.status != 'APPROVED')
    BEGIN SELECT RAISE(ABORT,'approval step out of order'); END''',
  r'''CREATE TRIGGER approval_step_decided_immutable
    BEFORE UPDATE ON approval_steps
    WHEN OLD.status != 'PENDING'
    BEGIN SELECT RAISE(ABORT,'decided approval step is immutable'); END''',
  r'''CREATE TRIGGER approval_request_final_immutable
    BEFORE UPDATE ON approval_requests
    WHEN OLD.status != 'PENDING'
      AND (NEW.status != OLD.status OR NEW.title != OLD.title
           OR NEW.entity_id != OLD.entity_id)
    BEGIN SELECT RAISE(ABORT,'decided approval request is immutable'); END''',
  r'''CREATE TRIGGER approval_request_scope
    BEFORE INSERT ON approval_requests
    WHEN NEW.contract_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'approval contract scope mismatch'); END''',
  r'''CREATE TRIGGER statement_approval_lock
    BEFORE UPDATE OF gross_rial, vat_rial, deductions_rial, statement_date
      ON statements
    WHEN EXISTS (
      SELECT 1 FROM approval_requests r
      WHERE r.entity_type='statement' AND r.entity_id=OLD.id
        AND r.status='APPROVED')
    BEGIN SELECT RAISE(ABORT,'approved statement is locked by workflow'); END''',
  r'''CREATE TRIGGER statement_approval_delete_guard
    BEFORE DELETE ON statements
    WHEN EXISTS (
      SELECT 1 FROM approval_requests r
      WHERE r.entity_type='statement' AND r.entity_id=OLD.id
        AND r.status='APPROVED')
    BEGIN SELECT RAISE(ABORT,'approved statement cannot be deleted'); END''',
];

Future<void> upgradeEnterpriseDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 13 && newVersion >= 13) {
    for (final sql in enterpriseV13Sql) {
      await db.execute(sql);
    }
  }
}
