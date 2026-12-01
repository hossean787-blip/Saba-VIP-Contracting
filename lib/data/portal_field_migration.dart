import 'package:sqflite/sqflite.dart';

/// v13 -> v14: secure portal accounts and offline field-work synchronization.
///
/// Portal users are external clients/subcontractors with their own password
/// hash and explicit contract grants. Field records are created offline with a
/// client idempotency key and synchronized through a queue; repeated syncs do
/// not duplicate rows.
const portalFieldV14Sql = <String>[
  r'''CREATE TABLE portal_users (
    id INTEGER PRIMARY KEY,
    company_id INTEGER REFERENCES companies(id) ON DELETE RESTRICT,
    username TEXT NOT NULL UNIQUE CHECK(length(trim(username)) BETWEEN 3 AND 80),
    password_hash TEXT NOT NULL CHECK(length(password_hash) >= 32),
    password_salt TEXT NOT NULL CHECK(length(password_salt) >= 16),
    display_name TEXT NOT NULL CHECK(length(trim(display_name)) BETWEEN 2 AND 120),
    role TEXT NOT NULL CHECK(role IN ('CLIENT','SUBCONTRACTOR','ADMIN')),
    status TEXT NOT NULL DEFAULT 'ACTIVE' CHECK(status IN ('ACTIVE','SUSPENDED','CLOSED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    last_login_at TEXT
  )''',
  r'''CREATE TABLE portal_user_contracts (
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE CASCADE,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    permission TEXT NOT NULL CHECK(permission IN ('VIEW','REQUEST','UPLOAD')),
    granted_at TEXT NOT NULL DEFAULT (datetime('now')),
    PRIMARY KEY(user_id, contract_id)
  )''',
  r'''CREATE TRIGGER portal_grant_scope
    BEFORE INSERT ON portal_user_contracts
    BEGIN
      SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM portal_users u JOIN contracts c ON c.id = NEW.contract_id
        WHERE u.id = NEW.user_id
          AND (u.company_id IS NULL OR u.company_id = c.company_id)
      ) THEN RAISE(ABORT,'portal grant scope mismatch') END;
    END''',
  r'''CREATE TABLE portal_sessions (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL CHECK(length(token_hash) = 64),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    expires_at TEXT NOT NULL,
    revoked_at TEXT
  )''',
  r'''CREATE INDEX idx_portal_sessions_user ON portal_sessions(user_id,expires_at)''',
  r'''CREATE TABLE portal_documents (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    file_name TEXT NOT NULL CHECK(length(trim(file_name)) BETWEEN 1 AND 200),
    mime_type TEXT NOT NULL CHECK(length(mime_type) BETWEEN 3 AND 120),
    byte_size INTEGER NOT NULL CHECK(byte_size BETWEEN 1 AND 10485760),
    sha256 TEXT NOT NULL CHECK(length(sha256) = 64),
    content BLOB NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER portal_document_grant
    BEFORE INSERT ON portal_documents
    BEGIN
      SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM portal_user_contracts g
        WHERE g.user_id = NEW.user_id AND g.contract_id = NEW.contract_id
          AND g.permission = 'UPLOAD'
      ) THEN RAISE(ABORT,'portal document upload is not authorized') END;
      SELECT CASE WHEN NEW.byte_size != length(NEW.content)
        THEN RAISE(ABORT,'portal document size mismatch') END;
    END''',
  r'''CREATE TRIGGER portal_document_immutable
    BEFORE UPDATE ON portal_documents
    BEGIN SELECT RAISE(ABORT,'portal document is immutable'); END''',
  r'''CREATE TABLE portal_requests (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    request_type TEXT NOT NULL
      CHECK(request_type IN ('SETTLEMENT','DOCUMENT','PAYMENT','OTHER')),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    body TEXT,
    amount_rial INTEGER NOT NULL DEFAULT 0 CHECK(amount_rial >= 0),
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','IN_REVIEW','APPROVED','REJECTED','CLOSED')),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    decided_at TEXT,
    decision_note TEXT
  )''',
  r'''CREATE TRIGGER portal_request_grant
    BEFORE INSERT ON portal_requests
    BEGIN
      SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM portal_user_contracts g
        WHERE g.user_id = NEW.user_id AND g.contract_id = NEW.contract_id
          AND g.permission IN ('REQUEST','UPLOAD')
      ) THEN RAISE(ABORT,'portal request is not authorized') END;
    END''',
  r'''CREATE TABLE portal_messages (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    sender_role TEXT NOT NULL CHECK(sender_role IN ('PORTAL','OWNER')),
    body TEXT NOT NULL CHECK(length(trim(body)) BETWEEN 1 AND 2000),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    read_at TEXT
  )''',
  r'''CREATE TRIGGER portal_message_grant
    BEFORE INSERT ON portal_messages
    BEGIN
      SELECT CASE WHEN NOT EXISTS (
        SELECT 1 FROM portal_user_contracts g
        WHERE g.user_id = NEW.user_id AND g.contract_id = NEW.contract_id
      ) THEN RAISE(ABORT,'portal message is not authorized') END;
    END''',
  r'''CREATE TABLE portal_notifications (
    id INTEGER PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES portal_users(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK(length(trim(kind)) BETWEEN 2 AND 40),
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    body TEXT,
    is_read INTEGER NOT NULL DEFAULT 0 CHECK(is_read IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE field_reports (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    report_date TEXT NOT NULL,
    weather TEXT,
    progress_percent INTEGER NOT NULL DEFAULT 0 CHECK(progress_percent BETWEEN 0 AND 100),
    notes TEXT,
    created_by TEXT,
    sync_status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(sync_status IN ('PENDING','SYNCED','CONFLICT')),
    client_report_id TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    updated_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, client_report_id)
  )''',
  r'''CREATE TRIGGER field_report_scope
    BEFORE INSERT ON field_reports
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field report scope mismatch'); END''',
  r'''CREATE TABLE field_report_photos (
    id INTEGER PRIMARY KEY,
    report_id INTEGER NOT NULL REFERENCES field_reports(id) ON DELETE CASCADE,
    file_name TEXT NOT NULL CHECK(length(trim(file_name)) BETWEEN 1 AND 200),
    mime_type TEXT NOT NULL CHECK(length(mime_type) BETWEEN 3 AND 120),
    byte_size INTEGER NOT NULL CHECK(byte_size BETWEEN 1 AND 10485760),
    sha256 TEXT NOT NULL CHECK(length(sha256) = 64),
    content BLOB NOT NULL,
    latitude REAL,
    longitude REAL,
    captured_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER field_photo_size
    BEFORE INSERT ON field_report_photos
    BEGIN
      SELECT CASE WHEN NEW.byte_size != length(NEW.content)
        THEN RAISE(ABORT,'field photo size mismatch') END;
    END''',
  r'''CREATE TABLE field_attendance (
    id INTEGER PRIMARY KEY,
    report_id INTEGER NOT NULL REFERENCES field_reports(id) ON DELETE CASCADE,
    person_name TEXT NOT NULL CHECK(length(trim(person_name)) BETWEEN 2 AND 120),
    role TEXT,
    status TEXT NOT NULL CHECK(status IN ('PRESENT','ABSENT','LATE')),
    hours_milli INTEGER NOT NULL DEFAULT 0 CHECK(hours_milli >= 0 AND hours_milli <= 24000),
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TABLE field_material_requests (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    item_name TEXT NOT NULL CHECK(length(trim(item_name)) BETWEEN 2 AND 200),
    quantity_milli INTEGER NOT NULL DEFAULT 0 CHECK(quantity_milli >= 0),
    needed_by TEXT,
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','APPROVED','REJECTED','FULFILLED','CANCELLED')),
    requested_by TEXT,
    sync_status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(sync_status IN ('PENDING','SYNCED','CONFLICT')),
    client_request_id TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    decided_at TEXT,
    UNIQUE(company_id, client_request_id)
  )''',
  r'''CREATE TRIGGER field_material_scope
    BEFORE INSERT ON field_material_requests
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field material request scope mismatch'); END''',
  r'''CREATE TABLE field_defects (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    severity TEXT NOT NULL CHECK(severity IN ('LOW','MEDIUM','HIGH','CRITICAL')),
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','IN_PROGRESS','RESOLVED','CLOSED')),
    description TEXT,
    reported_at TEXT NOT NULL,
    resolved_at TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER field_defect_scope
    BEFORE INSERT ON field_defects
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field defect scope mismatch'); END''',
  r'''CREATE TABLE field_obstacles (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    impact_days INTEGER NOT NULL DEFAULT 0 CHECK(impact_days >= 0),
    impact_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(impact_cost_rial >= 0),
    status TEXT NOT NULL DEFAULT 'OPEN'
      CHECK(status IN ('OPEN','MITIGATED','CLOSED')),
    description TEXT,
    reported_at TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER field_obstacle_scope
    BEFORE INSERT ON field_obstacles
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field obstacle scope mismatch'); END''',
  r'''CREATE TABLE field_incidents (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    severity TEXT NOT NULL CHECK(severity IN ('LOW','MEDIUM','HIGH','CRITICAL')),
    description TEXT,
    occurred_at TEXT NOT NULL,
    reported_at TEXT NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER field_incident_scope
    BEFORE INSERT ON field_incidents
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field incident scope mismatch'); END''',
  r'''CREATE TABLE field_minutes (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    meeting_date TEXT NOT NULL,
    title TEXT NOT NULL CHECK(length(trim(title)) BETWEEN 2 AND 250),
    attendees TEXT,
    decisions TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  r'''CREATE TRIGGER field_minutes_scope
    BEFORE INSERT ON field_minutes
    WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
    )
    BEGIN SELECT RAISE(ABORT,'field minutes scope mismatch'); END''',
  r'''CREATE TABLE field_sync_queue (
    id INTEGER PRIMARY KEY,
    entity_type TEXT NOT NULL CHECK(length(trim(entity_type)) BETWEEN 2 AND 40),
    entity_id INTEGER NOT NULL,
    operation TEXT NOT NULL CHECK(operation IN ('CREATE','UPDATE','DELETE')),
    client_key TEXT NOT NULL,
    payload_json TEXT,
    status TEXT NOT NULL DEFAULT 'PENDING'
      CHECK(status IN ('PENDING','SYNCED','FAILED','CONFLICT')),
    attempts INTEGER NOT NULL DEFAULT 0 CHECK(attempts >= 0),
    last_error TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    synced_at TEXT,
    UNIQUE(entity_type, client_key)
  )''',
];

Future<void> upgradePortalFieldDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 14 && newVersion >= 14) {
    for (final sql in portalFieldV14Sql) {
      await db.execute(sql);
    }
  }
}
