"""SQLite v13 enterprise guards: tenders, risk, fleet, FX, approvals."""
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
    ('payment_migration.dart', 'paymentV11Sql'),
    ('inventory_migration.dart', 'inventoryV12Sql'),
    ('enterprise_migration.dart', 'enterpriseV13Sql'),
]


class EnterpriseV13Tests(unittest.TestCase):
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
            "INSERT INTO currencies(code,name,decimals) VALUES('USD','Dollar',2)")
        self.db.execute('PRAGMA user_version=13')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_prior_data_kept_and_version_is_13(self):
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (13,))

    def test_tender_transition_and_closed_lock(self):
        self.db.execute(
            "INSERT INTO tender_opportunities(company_id,tender_no,title,"
            "client_name,submission_deadline,estimated_cost_rial,bid_price_rial)"
            " VALUES(1,'T1','Tender','Client','2026-12-01',1000,1200)")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE tender_opportunities SET status='WON' WHERE id=1")
        self.db.rollback()
        with self.db:
            self.db.execute(
                "UPDATE tender_opportunities SET status='SUBMITTED' WHERE id=1")
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE tender_opportunities SET status='WON' WHERE id=1")
        self.db.rollback()
        self.db.execute(
            "INSERT INTO contracts(id,company_id,contract_no,title,"
            "employer_party_id,contractor_party_id,start_date,amount_rial)"
            " VALUES(9,1,'T-C','Tender',1,1,'2026-12-02',1200)")
        self.db.execute(
            "UPDATE tender_opportunities SET status='WON',contract_id=9"
            " WHERE id=1")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE tender_opportunities SET bid_price_rial=1 WHERE id=1")
        self.db.rollback()

    def test_tender_contract_must_belong_to_company(self):
        self.db.execute(
            "INSERT INTO tender_opportunities(company_id,tender_no,title,"
            "client_name,submission_deadline,estimated_cost_rial,bid_price_rial)"
            " VALUES(1,'T2','Tender','Client','2026-12-01',1000,1200)")
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE tender_opportunities SET status='WON',"
                    "contract_id=2 WHERE id=1")
        self.db.rollback()

    def test_risk_scope_and_score(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO risk_register(company_id,contract_id,title,"
                "category,probability,impact,score)"
                " VALUES(1,2,'Cross','TIME',3,3,9)")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO risk_register(company_id,contract_id,title,"
                "category,probability,impact,score)"
                " VALUES(1,1,'Wrong','TIME',3,3,8)")
        self.db.rollback()
        self.db.execute(
            "INSERT INTO risk_register(company_id,contract_id,title,category,"
            "probability,impact,score) VALUES(1,1,'Valid','TIME',3,5,15)")
        self.db.commit()

    def test_fleet_usage_scope_and_immutability(self):
        self.db.execute(
            "INSERT INTO fleet_assets(id,company_id,code,name,kind)"
            " VALUES(1,1,'A','Machine','MACHINE')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO fleet_usages(asset_id,contract_id,work_date,"
                "hours_milli) VALUES(1,2,'2026-12-01',1000)")
        self.db.rollback()
        self.db.execute(
            "INSERT INTO fleet_usages(asset_id,contract_id,work_date,"
            "hours_milli) VALUES(1,1,'2026-12-01',1000)")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE fleet_usages SET hours_milli=2000 WHERE id=1")
        self.db.rollback()

    def test_approval_steps_must_run_in_order_and_are_immutable(self):
        self.db.execute(
            "INSERT INTO approval_requests(id,company_id,contract_id,"
            "entity_type,entity_id,title) VALUES(1,1,1,'statement',1,'Approve')")
        self.db.executemany(
            "INSERT INTO approval_steps(request_id,step_no,approver_name)"
            " VALUES(1,?,?)", [(1, 'First'), (2, 'Second')])
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE approval_steps SET status='APPROVED'"
                " WHERE request_id=1 AND step_no=2")
        self.db.rollback()
        self.db.execute(
            "UPDATE approval_steps SET status='APPROVED'"
            " WHERE request_id=1 AND step_no=1")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE approval_steps SET note='changed'"
                " WHERE request_id=1 AND step_no=1")
        self.db.rollback()

    def test_approved_statement_is_locked_by_workflow(self):
        self.db.execute(
            "INSERT INTO statements(id,contract_id,statement_no,statement_date,"
            "gross_rial,vat_rial,deductions_rial,status)"
            " VALUES(1,1,'S1','2026-11-01',1000,0,0,'APPROVED')")
        self.db.execute(
            "INSERT INTO approval_requests(id,company_id,contract_id,"
            "entity_type,entity_id,title,status)"
            " VALUES(1,1,1,'statement',1,'Approve','APPROVED')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE statements SET gross_rial=2000 WHERE id=1")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM statements WHERE id=1')
        self.db.rollback()

    def test_fx_rate_uniqueness(self):
        self.db.execute(
            "INSERT INTO fx_rates(company_id,currency_code,rate_date,rate_rial)"
            " VALUES(1,'USD','2026-11-01',500000)")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO fx_rates(company_id,currency_code,rate_date,"
                "rate_rial) VALUES(1,'USD','2026-11-01',600000)")
        self.db.rollback()

    def test_document_scope_and_size_guard(self):
        self.db.execute(
            "INSERT INTO tender_opportunities(id,company_id,tender_no,title,"
            "client_name,submission_deadline,estimated_cost_rial,bid_price_rial)"
            " VALUES(1,1,'T3','Tender','Client','2026-12-01',1000,1200)")
        self.db.execute(
            "INSERT INTO legal_cases(id,company_id,contract_id,title,kind,"
            "counterparty,opened_on) VALUES(1,1,1,'Case','CLAIM','Other',"
            "'2026-11-01')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO enterprise_documents(company_id,entity_type,"
                "entity_id,file_name,mime_type,byte_size,sha256,content)"
                " VALUES(1,'legal',1,'f.pdf','application/pdf',4,?,x'0102')",
                ('0' * 64,))
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO enterprise_documents(company_id,entity_type,"
                "entity_id,file_name,mime_type,byte_size,sha256,content)"
                " VALUES(2,'legal',1,'f.pdf','application/pdf',2,?,x'0102')",
                ('0' * 64,))
        self.db.rollback()
        self.db.execute(
            "INSERT INTO enterprise_documents(company_id,entity_type,"
            "entity_id,file_name,mime_type,byte_size,sha256,content)"
            " VALUES(1,'tender',1,'f.pdf','application/pdf',2,?,x'0102')",
            ('0' * 64,))
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE enterprise_documents SET file_name='x.pdf' WHERE id=1")
        self.db.rollback()


if __name__ == '__main__':
    unittest.main()
