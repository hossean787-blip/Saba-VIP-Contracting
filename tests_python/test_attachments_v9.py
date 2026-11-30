"""SQLite v9 document attachments, scope guards and backup preservation."""
import pathlib
import re
import sqlite3
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCHEMA = (ROOT / 'assets/db/schema.sql').read_text(encoding='utf-8')


def statements(filename, array_name):
    code = (ROOT / 'lib/data' / filename).read_text(encoding='utf-8')
    match = re.search(r'const ' + array_name + r' = <String>\[(.*?)\];',
                      code, re.S)
    assert match, filename
    return [a or b for a, b in re.findall(
        r"r'''(.*?)'''|'([^']+)'", match.group(1), re.S)]


MIGRATIONS = [
    ('expense_migration.dart', 'expenseV2Sql'),
    ('receipt_migration.dart', 'receiptV3Sql'),
    ('receivables_migration.dart', 'receivablesV4Sql'),
    ('boq_migration.dart', 'boqV5Sql'),
    ('deduction_migration.dart', 'deductionV6Sql'),
    ('adjustment_migration.dart', 'adjustmentV7Sql'),
    ('variation_migration.dart', 'variationV8Sql'),
    ('guarantee_migration.dart', 'guaranteeV8Sql'),
    ('attachment_migration.dart', 'attachmentV9Sql'),
]


class AttachmentsV9Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        self.db.execute("INSERT INTO companies(id,name) VALUES(1,'C1'),(2,'C2')")
        self.db.executemany(
            "INSERT INTO parties(id,company_id,full_name,type)"
            " VALUES (?,?,'Holder','COMPANY')", [(1, 1), (2, 2)])
        self.db.executemany(
            "INSERT INTO contracts(id,company_id,contract_no,title,"
            "employer_party_id,contractor_party_id,start_date,amount_rial)"
            " VALUES (?,?,?,'Project',?,?,'2026-11-01',5000000)",
            [(1, 1, 'A', 1, 1), (2, 2, 'B', 2, 2)])
        self.db.execute(
            "INSERT INTO expenses(id,contract_id,expense_date,category,"
            "amount_rial) VALUES(1,1,'2026-11-10','مصالح',100000)")
        self.db.execute(
            "INSERT INTO statements(id,contract_id,statement_no,statement_date,"
            "gross_rial,status) VALUES(1,1,'S1','2026-11-20',1000000,'APPROVED')")
        for filename, variable in MIGRATIONS:
            for sql in statements(filename, variable):
                self.db.execute(sql)
        self.db.execute('PRAGMA user_version=9')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def add_attachment(self, contract_id=1, company_id=1, entity='expense',
                       entity_id=1, name='invoice.pdf', size=4,
                       content=b'\x01\x02\x03\x04', digest='a' * 64):
        with self.db:
            self.db.execute(
                "INSERT INTO document_attachments(company_id,contract_id,"
                "entity_type,entity_id,file_name,mime_type,byte_size,sha256,"
                "content) VALUES(?,?,?,?,?,'application/pdf',?,?,?)",
                (company_id, contract_id, entity, entity_id, name, size,
                 digest, content))

    def test_attachment_round_trip_and_version(self):
        self.add_attachment()
        row = self.db.execute(
            "SELECT file_name,byte_size,sha256,content FROM "
            "document_attachments").fetchone()
        self.assertEqual(row[0], 'invoice.pdf')
        self.assertEqual(row[1], 4)
        self.assertEqual(row[2], 'a' * 64)
        self.assertEqual(bytes(row[3]), b'\x01\x02\x03\x04')
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (9,))

    def test_cross_contract_and_cross_company_links_are_rejected(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_attachment(contract_id=2, company_id=2, entity_id=1)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_attachment(contract_id=1, company_id=1,
                                entity='contract', entity_id=2)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_attachment(entity='statement', entity_id=2)

    def test_declared_size_must_match_actual_content(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_attachment(size=5)

    def test_attachment_metadata_and_bytes_are_immutable(self):
        self.add_attachment()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE document_attachments SET file_name='other.pdf'")
        self.assertEqual(self.db.execute(
            "SELECT file_name FROM document_attachments").fetchone()[0],
            'invoice.pdf')

    def test_attachment_can_be_deleted_by_explicit_action(self):
        self.add_attachment()
        with self.db:
            self.db.execute('DELETE FROM document_attachments')
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM document_attachments').fetchone(), (0,))

    def test_snapshot_copy_preserves_attachment_bytes(self):
        self.add_attachment(name='چک-بانکی.png', content=b'PNGDATA-123',
                            size=11, digest='b' * 64)
        self.db.commit()
        with tempfile.TemporaryDirectory() as folder:
            copy = pathlib.Path(folder) / 'snapshot.sqlite'
            self.db.execute('VACUUM INTO ?', (str(copy),))
            backup = sqlite3.connect(copy)
            try:
                name, size, digest, content = backup.execute(
                    "SELECT file_name,byte_size,sha256,content FROM "
                    "document_attachments").fetchone()
                self.assertEqual(name, 'چک-بانکی.png')
                self.assertEqual(size, 11)
                self.assertEqual(digest, 'b' * 64)
                self.assertEqual(bytes(content), b'PNGDATA-123')
                self.assertEqual(backup.execute('PRAGMA quick_check').fetchone(),
                                 ('ok',))
            finally:
                backup.close()


if __name__ == '__main__':
    unittest.main()
