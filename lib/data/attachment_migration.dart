import 'package:sqflite/sqflite.dart';

/// v8 -> v9: contract/expense/statement file attachments.
///
/// Bytes live in the same SQLite file as accounting data, so the existing
/// AES-256-GCM snapshot backup contains every document without a second
/// archive format. Links are immutable and cross-contract links are rejected
/// by SQLite itself, not only by the UI.
const attachmentV9Sql = <String>[
  r'''CREATE TABLE document_attachments (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    entity_type TEXT NOT NULL CHECK(entity_type IN ('contract','expense','statement')),
    entity_id INTEGER NOT NULL,
    file_name TEXT NOT NULL CHECK(length(trim(file_name)) BETWEEN 1 AND 200),
    mime_type TEXT NOT NULL CHECK(length(mime_type) BETWEEN 3 AND 120),
    byte_size INTEGER NOT NULL CHECK(byte_size BETWEEN 1 AND 10485760),
    sha256 TEXT NOT NULL CHECK(length(sha256) = 64),
    content BLOB NOT NULL,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_document_attachments_entity ON document_attachments(contract_id,entity_type,entity_id)',
  r'''CREATE TRIGGER attachment_scope_guard
    BEFORE INSERT ON document_attachments
    BEGIN
      SELECT CASE
        WHEN NEW.entity_type = 'contract' AND NOT EXISTS (
          SELECT 1 FROM contracts c
          WHERE c.id = NEW.entity_id AND c.id = NEW.contract_id
            AND c.company_id = NEW.company_id
        ) THEN RAISE(ABORT,'attachment contract scope mismatch')
        WHEN NEW.entity_type = 'expense' AND NOT EXISTS (
          SELECT 1 FROM expenses e
          JOIN contracts c ON c.id = e.contract_id
          WHERE e.id = NEW.entity_id AND e.contract_id = NEW.contract_id
            AND c.company_id = NEW.company_id
        ) THEN RAISE(ABORT,'attachment expense scope mismatch')
        WHEN NEW.entity_type = 'statement' AND NOT EXISTS (
          SELECT 1 FROM statements s
          JOIN contracts c ON c.id = s.contract_id
          WHERE s.id = NEW.entity_id AND s.contract_id = NEW.contract_id
            AND c.company_id = NEW.company_id
        ) THEN RAISE(ABORT,'attachment statement scope mismatch')
      END;
      SELECT CASE WHEN NEW.byte_size != length(NEW.content)
        THEN RAISE(ABORT,'attachment size mismatch') END;
    END''',
  r'''CREATE TRIGGER attachment_immutable
    BEFORE UPDATE ON document_attachments
    BEGIN SELECT RAISE(ABORT,'attachment is immutable'); END''',
];

Future<void> upgradeAttachmentDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 9 && newVersion >= 9) {
    for (final sql in attachmentV9Sql) {
      await db.execute(sql);
    }
  }
}
