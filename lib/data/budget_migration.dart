import 'package:sqflite/sqflite.dart';

/// v13 -> v14: contract budgets with immutable approvals and an append-only
/// event trail. All amounts are integer RIAL and dates are ISO-8601 days.
const budgetV14Sql = <String>[
  r'''CREATE TABLE contract_budgets (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    category_code TEXT NOT NULL
      CHECK(category_code = 'ALL' OR length(trim(category_code)) BETWEEN 2 AND 40),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 180),
    budget_rial INTEGER NOT NULL CHECK(budget_rial > 0),
    period_start TEXT NOT NULL,
    period_end TEXT NOT NULL,
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','CLOSED','CANCELLED')),
    note TEXT,
    approved_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    CHECK(period_start <= period_end),
    UNIQUE(contract_id, category_code, period_start, period_end),
    CHECK(status != 'APPROVED' OR approved_at IS NOT NULL)
  )''',
  'CREATE INDEX idx_contract_budgets_scope ON contract_budgets(company_id,contract_id,status,period_start)',
  r'''CREATE TABLE contract_budget_events (
    id INTEGER PRIMARY KEY,
    budget_id INTEGER NOT NULL REFERENCES contract_budgets(id) ON DELETE RESTRICT,
    event_type TEXT NOT NULL CHECK(event_type IN ('CREATED','APPROVED','CLOSED','CANCELLED')),
    from_status TEXT,
    to_status TEXT,
    note TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER contract_budget_scope_guard
    BEFORE INSERT ON contract_budgets
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id=NEW.contract_id AND c.company_id=NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'budget contract scope mismatch'); END''',
  r'''CREATE TRIGGER contract_budget_scope_update_guard
    BEFORE UPDATE OF company_id,contract_id ON contract_budgets
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id=NEW.contract_id AND c.company_id=NEW.company_id)
    BEGIN SELECT RAISE(ABORT,'budget contract scope mismatch'); END''',
  r'''CREATE TRIGGER contract_budget_transition_fields_guard
    BEFORE UPDATE OF status ON contract_budgets
    WHEN NEW.status != OLD.status AND (
         NEW.company_id != OLD.company_id
      OR NEW.contract_id != OLD.contract_id
      OR NEW.category_code != OLD.category_code
      OR NEW.title != OLD.title
      OR NEW.budget_rial != OLD.budget_rial
      OR NEW.period_start != OLD.period_start
      OR NEW.period_end != OLD.period_end
      OR COALESCE(NEW.note,'') != COALESCE(OLD.note,''))
    BEGIN SELECT RAISE(ABORT,'budget fields cannot change during status transition'); END''',
  r'''CREATE TRIGGER contract_budget_status_guard
    BEFORE UPDATE OF status ON contract_budgets
    WHEN NOT ((OLD.status='DRAFT' AND NEW.status IN ('APPROVED','CANCELLED'))
           OR (OLD.status='APPROVED' AND NEW.status='CLOSED'))
    BEGIN SELECT RAISE(ABORT,'invalid budget status transition'); END''',
  r'''CREATE TRIGGER contract_budget_lock_guard
    BEFORE UPDATE ON contract_budgets
    WHEN OLD.status != 'DRAFT' AND (
         NEW.company_id != OLD.company_id
      OR NEW.contract_id != OLD.contract_id
      OR NEW.category_code != OLD.category_code
      OR NEW.title != OLD.title
      OR NEW.budget_rial != OLD.budget_rial
      OR NEW.period_start != OLD.period_start
      OR NEW.period_end != OLD.period_end
      OR COALESCE(NEW.note,'') != COALESCE(OLD.note,'')
      OR COALESCE(NEW.approved_at,'') != COALESCE(OLD.approved_at,''))
    BEGIN SELECT RAISE(ABORT,'approved budget is immutable'); END''',
  r'''CREATE TRIGGER contract_budget_event_insert
    AFTER INSERT ON contract_budgets
    BEGIN
      INSERT INTO contract_budget_events
        (budget_id,event_type,to_status,note)
      VALUES (NEW.id,'CREATED',NEW.status,NEW.note);
    END''',
  r'''CREATE TRIGGER contract_budget_event_status
    AFTER UPDATE OF status ON contract_budgets
    WHEN NEW.status != OLD.status
    BEGIN
      INSERT INTO contract_budget_events
        (budget_id,event_type,from_status,to_status,note)
      VALUES (
        NEW.id,
        CASE NEW.status
          WHEN 'APPROVED' THEN 'APPROVED'
          WHEN 'CLOSED' THEN 'CLOSED'
          WHEN 'CANCELLED' THEN 'CANCELLED'
        END,
        OLD.status,NEW.status,NEW.note
      );
    END''',
  r'''CREATE TRIGGER contract_budget_event_immutable_update
    BEFORE UPDATE ON contract_budget_events
    BEGIN SELECT RAISE(ABORT,'budget history is immutable'); END''',
  r'''CREATE TRIGGER contract_budget_event_immutable_delete
    BEFORE DELETE ON contract_budget_events
    BEGIN SELECT RAISE(ABORT,'budget history is immutable'); END''',
];

Future<void> upgradeBudgetDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 14 && newVersion >= 14) {
    for (final sql in budgetV14Sql) {
      await db.execute(sql);
    }
  }
}
