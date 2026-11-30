"""SQLite v6->v7 documented contract adjustment ledger and final wiring."""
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


class AdjustmentMigrationTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        self.db.executemany('INSERT INTO companies(id,name) VALUES (?,?)',
                            [(1, 'C1'), (2, 'C2')])
        self.db.executemany(
            "INSERT INTO parties(id,company_id,full_name,type)"
            " VALUES (?,?,'Holder','COMPANY')", [(1, 1), (2, 1), (3, 2), (4, 2)])
        self.db.executemany(
            "INSERT INTO contracts(id,company_id,contract_no,title,"
            "employer_party_id,contractor_party_id,start_date,amount_rial)"
            " VALUES (?,?,?,'Project',?,?,'2026-11-01',?)",
            [(1, 1, 'A', 1, 2, 5000000), (2, 2, 'B', 3, 4, 1000000)])
        for filename, variable in [
            ('expense_migration.dart', 'expenseV2Sql'),
            ('receipt_migration.dart', 'receiptV3Sql'),
            ('receivables_migration.dart', 'receivablesV4Sql'),
            ('boq_migration.dart', 'boqV5Sql'),
            ('deduction_migration.dart', 'deductionV6Sql'),
            ('adjustment_migration.dart', 'adjustmentV7Sql'),
        ]:
            for sql in statements(filename, variable):
                self.db.execute(sql)
        self.db.execute('PRAGMA user_version=7')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def add(self, amount, contract_id=1, title='تعدیل مستند',
            basis='نامه ۱۲/۳۴۵', date='2026-11-01'):
        with self.db:
            self.db.execute(
                'INSERT INTO contract_adjustments'
                '(contract_id,adjustment_date,title,basis_ref,amount_rial)'
                ' VALUES (?,?,?,?,?)',
                (contract_id, date, title, basis, amount))

    def total(self, contract_id=1):
        return self.db.execute(
            'SELECT COALESCE(SUM(amount_rial),0) FROM contract_adjustments'
            ' WHERE contract_id=?', (contract_id,)).fetchone()[0]

    def test_original_contract_is_untouched(self):
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        self.assertEqual(self.total(), 0)
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (7,))
        self.assertEqual(self.db.execute('PRAGMA foreign_key_check').fetchall(), [])
        self.assertEqual(self.db.execute('PRAGMA integrity_check').fetchone(),
                         ('ok',))

    def test_positive_and_negative_lines_sum_per_contract(self):
        self.add(1200000)
        self.add(-200000)
        self.add(500000, contract_id=2)
        self.assertEqual(self.total(1), 1000000)
        self.assertEqual(self.total(2), 500000)
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_adjustments').fetchone(), (3,))

    def test_adjusted_value_cannot_go_negative(self):
        self.add(100000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(-5100001)
        self.assertEqual(self.total(), 100000)

    def test_invalid_amounts_and_missing_documents_are_rejected(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(0)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(100, basis='x')
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(100, title='x')
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(100, contract_id=999)
        self.assertEqual(self.total(), 0)

    def test_lines_are_immutable(self):
        self.add(250000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                'UPDATE contract_adjustments SET amount_rial=1 WHERE id=1')
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM contract_adjustments WHERE id=1')
        self.db.rollback()
        self.assertEqual(self.total(), 250000)

    def test_store_and_ui_are_wired(self):
        store = (ROOT / 'lib/data/offline_store.dart').read_text(
            encoding='utf-8')
        self.assertIn('databaseVersion = 13', store)
        self.assertIn('upgradeAdjustmentDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn("'contract_adjustments'", store)
        adjustment_store = (ROOT / 'lib/data/contract_adjustment_store.dart'
                            ).read_text(encoding='utf-8')
        self.assertIn('addContractAdjustment', adjustment_store)
        self.assertIn('checkedAdjustedAmount', adjustment_store)
        detail = (ROOT / 'lib/screens/contract_detail.dart').read_text(
            encoding='utf-8')
        self.assertIn('ContractAdjustmentsScreen', detail)
        self.assertIn('SubcontractorsScreen', detail)
        subcontract_store = (ROOT / 'lib/data/subcontractor_store.dart'
                            ).read_text(encoding='utf-8')
        self.assertIn("category_code='subcontract'", subcontract_store)


if __name__ == '__main__':
    unittest.main()
