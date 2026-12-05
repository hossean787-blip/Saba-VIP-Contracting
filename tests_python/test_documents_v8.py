"""SQLite v7->v8 variation orders and guarantees, plus final wiring."""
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


class ContractDocumentsV8Tests(unittest.TestCase):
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
        for filename, variable in [
            ('expense_migration.dart', 'expenseV2Sql'),
            ('receipt_migration.dart', 'receiptV3Sql'),
            ('receivables_migration.dart', 'receivablesV4Sql'),
            ('boq_migration.dart', 'boqV5Sql'),
            ('deduction_migration.dart', 'deductionV6Sql'),
            ('adjustment_migration.dart', 'adjustmentV7Sql'),
            ('variation_migration.dart', 'variationV8Sql'),
            ('guarantee_migration.dart', 'guaranteeV8Sql'),
        ]:
            for sql in statements(filename, variable):
                self.db.execute(sql)
        self.db.execute('PRAGMA user_version=8')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def add_variation(self, number='CO-1', status='DRAFT', contract_id=1,
                      amount=1000000, days=10):
        with self.db:
            self.db.execute(
                'INSERT INTO contract_variations(contract_id,variation_no,'
                'variation_date,title,amount_rial,time_impact_days,status,'
                'basis_ref) VALUES(?,?,?,?,?,?,?,?)',
                (contract_id, number, '2026-11-10', 'خاکبرداری اضافه',
                 amount, days, status, 'نامه ۱۲/۴۵'))

    def add_guarantee(self, number='G-1', status='ACTIVE', amount=2000000,
                      expiry='2027-11-01'):
        with self.db:
            self.db.execute(
                'INSERT INTO contract_guarantees(contract_id,kind,guarantee_no,'
                'issuer,amount_rial,issue_date,expiry_date,basis_ref,status)'
                ' VALUES(1,?,?,?,?,?,?,?,?)',
                ('performance', number, 'بانک ملت', amount, '2026-11-01',
                 expiry, 'بند ۱۲', status))

    def test_tables_and_previous_data_are_preserved(self):
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (8,))
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_variations').fetchone(), (0,))
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_guarantees').fetchone(), (0,))
        self.assertEqual(self.db.execute('PRAGMA foreign_key_check').fetchall(),
                         [])
        self.assertEqual(self.db.execute('PRAGMA integrity_check').fetchone(),
                         ('ok',))

    def test_approved_variation_is_locked_and_decision_is_final(self):
        self.add_variation()
        with self.db:
            self.db.execute(
                "UPDATE contract_variations SET status='APPROVED' WHERE id=1")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                'UPDATE contract_variations SET amount_rial=9 WHERE id=1')
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM contract_variations WHERE id=1')
        self.db.rollback()
        self.assertEqual(self.db.execute(
            'SELECT status,amount_rial FROM contract_variations WHERE id=1')
            .fetchone(), ('APPROVED', 1000000))

    def test_variation_numbers_unique_per_contract_and_draft_deletable(self):
        self.add_variation()
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_variation()
        self.add_variation(number='CO-1', contract_id=2)
        with self.db:
            self.db.execute('DELETE FROM contract_variations WHERE id=1')
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_variations WHERE contract_id=1')
            .fetchone(), (0,))

    def test_variation_requires_valid_impact_and_status(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_variation(days=3651)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_variation(status='UNKNOWN')
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_variation(number='')
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_variations').fetchone(), (0,))

    def test_guarantee_terms_immutable_and_release_is_final(self):
        self.add_guarantee()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                'UPDATE contract_guarantees SET amount_rial=1 WHERE id=1')
        self.db.rollback()
        with self.db:
            self.db.execute(
                "UPDATE contract_guarantees SET status='RELEASED',"
                " status_note='نامه آزادسازی ۱۲' WHERE id=1")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_guarantees SET status='CLAIMED' WHERE id=1")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM contract_guarantees WHERE id=1')
        self.db.rollback()
        self.assertEqual(self.db.execute(
            'SELECT status,amount_rial FROM contract_guarantees WHERE id=1')
            .fetchone(), ('RELEASED', 2000000))

    def test_guarantee_requires_positive_amount_and_valid_dates(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_guarantee(amount=0)
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_guarantee(expiry='2026-10-01')
        with self.assertRaises(sqlite3.IntegrityError):
            self.add_guarantee(status='UNKNOWN')
        self.assertEqual(self.db.execute(
            'SELECT COUNT(*) FROM contract_guarantees').fetchone(), (0,))

    def test_wiring_and_report_exports_are_present(self):
        store = (ROOT / 'lib/data/offline_store.dart').read_text(
            encoding='utf-8')
        self.assertIn('databaseVersion = 16', store)
        self.assertIn('upgradeVariationDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn('upgradeGuaranteeDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn("'contract_variations'", store)
        self.assertIn("'contract_guarantees'", store)
        detail = (ROOT / 'lib/screens/contract_detail.dart').read_text(
            encoding='utf-8')
        self.assertIn('VariationsScreen', detail)
        self.assertIn('GuaranteesScreen', detail)
        report_screen = (ROOT / 'lib/screens/report_screen.dart').read_text(
            encoding='utf-8')
        self.assertIn("'variations'", report_screen)
        self.assertIn("'guarantees'", report_screen)
        report_model = (ROOT / 'lib/reports/report_model.dart').read_text(
            encoding='utf-8')
        self.assertIn("'variations' => 'دستورکار/تغییر'", report_model)


if __name__ == '__main__':
    unittest.main()
