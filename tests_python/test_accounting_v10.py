"""SQLite v10 double-entry ledger guards and preservation of prior data."""
import pathlib
import re
import sqlite3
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
    ('accounting_migration.dart', 'accountingV10Sql'),
]


class AccountingV10Tests(unittest.TestCase):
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
        for filename, variable in MIGRATIONS:
            for sql in statements(filename, variable):
                self.db.execute(sql)
        self.db.execute(
            "INSERT INTO accounting_accounts(id,company_id,code,name,level,"
            "account_type) VALUES"
            "(1,1,'110101','صندوق','DETAIL','ASSET'),"
            "(2,1,'410101','درآمد','DETAIL','REVENUE'),"
            "(3,2,'110101','صندوق دو','DETAIL','ASSET')")
        self.db.execute('PRAGMA user_version=10')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def add_entry(self, number=1, source='MANUAL', source_id=None,
                  company_id=1, contract_id=1):
        cursor = self.db.execute(
            "INSERT INTO journal_entries(company_id,contract_id,entry_no,"
            "entry_date,description,source_type,source_id,status)"
            " VALUES(?,?,?,'2026-11-30','سند آزمون',?,?,'DRAFT')",
            (company_id, contract_id, number, source, source_id))
        return cursor.lastrowid

    def add_line(self, entry_id, account_id, debit=0, credit=0):
        self.db.execute(
            "INSERT INTO journal_lines(entry_id,account_id,debit_rial,"
            "credit_rial) VALUES(?,?,?,?)",
            (entry_id, account_id, debit, credit))
        # Keep the fixture durable so a rejected POST only rolls back itself.
        self.db.commit()

    def post(self, entry_id):
        with self.db:
            self.db.execute(
                "UPDATE journal_entries SET status='POSTED' WHERE id=?",
                (entry_id,))

    def test_prior_data_is_preserved_and_version_is_10(self):
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (10,))
        self.assertEqual(
            self.db.execute('SELECT COUNT(*) FROM journal_entries').fetchone(),
            (0,))

    def test_balanced_entry_posts_and_is_immutable(self):
        entry = self.add_entry()
        self.add_line(entry, 1, debit=1000)
        self.add_line(entry, 2, credit=1000)
        self.post(entry)
        self.assertEqual(
            self.db.execute(
                'SELECT status FROM journal_entries WHERE id=?', (entry,))
            .fetchone(), ('POSTED',))
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE journal_entries SET description='changed' "
                    'WHERE id=?', (entry,))
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute('DELETE FROM journal_entries WHERE id=?',
                                (entry,))

    def test_unbalanced_and_zero_entries_cannot_post(self):
        unbalanced = self.add_entry(number=2)
        self.add_line(unbalanced, 1, debit=1000)
        self.add_line(unbalanced, 2, credit=900)
        with self.assertRaises(sqlite3.IntegrityError):
            self.post(unbalanced)
        self.assertEqual(
            self.db.execute(
                'SELECT status FROM journal_entries WHERE id=?',
                (unbalanced,)).fetchone(), ('DRAFT',))
        zero = self.add_entry(number=3)
        # A 0/0 line is rejected at insert time, before it can reach POSTED.
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_line(zero, 1, debit=0, credit=0)
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM journal_lines WHERE entry_id=?',
            (zero,)).fetchone(), (0,))

    def test_automatic_projection_can_be_rebuilt_but_manual_cannot(self):
        auto = self.add_entry(number=4, source='EXPENSE', source_id=9)
        self.add_line(auto, 1, debit=500)
        self.add_line(auto, 2, credit=500)
        self.post(auto)
        with self.db:
            self.db.execute('DELETE FROM journal_entries WHERE id=?', (auto,))
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM journal_entries').fetchone(), (0,))

    def test_duplicate_source_document_is_rejected(self):
        auto = self.add_entry(number=5, source='EXPENSE', source_id=77)
        self.add_line(auto, 1, debit=10)
        self.add_line(auto, 2, credit=10)
        self.post(auto)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_entry(number=6, source='EXPENSE', source_id=77)

    def test_account_must_belong_to_entry_company(self):
        entry = self.add_entry(number=7)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_line(entry, 3, debit=100)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_entry(number=8, company_id=1, contract_id=2)

    def test_one_sided_line_check(self):
        entry = self.add_entry(number=9)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_line(entry, 1, debit=100, credit=100)


if __name__ == '__main__':
    unittest.main()
