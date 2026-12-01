"""SQLite v14 portal accounts and offline field-work guards."""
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
    ('portal_field_migration.dart', 'portalFieldV14Sql'),
]


class PortalFieldV14Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        self.db.execute("INSERT INTO companies(id,name) VALUES(1,'C1'),(2,'C2')")
        self.db.executemany(
            "INSERT INTO parties(id,company_id,full_name,type) "
            "VALUES (?,?,'Holder','COMPANY')", [(1, 1), (2, 2)])
        self.db.executemany(
            "INSERT INTO contracts(id,company_id,contract_no,title,"
            "employer_party_id,contractor_party_id,start_date,amount_rial) "
            "VALUES (?,?,?,'Project',?,?,'2026-11-01',5000000)",
            [(1, 1, 'A', 1, 1), (2, 2, 'B', 2, 2)])
        for filename, variable in MIGRATIONS:
            for sql in statements(filename, variable):
                self.db.execute(sql)
        self.db.execute('PRAGMA user_version=14')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_portal_user_and_grant_scope(self):
        self.db.execute(
            "INSERT INTO portal_users(id,company_id,username,password_hash,"
            "password_salt,display_name,role) VALUES(1,1,'user','hashvalue123456789012345678901234567890','saltvalue12345678','User','CLIENT')")
        self.db.commit()
        self.db.execute(
            "INSERT INTO portal_user_contracts(user_id,contract_id,permission) "
            "VALUES(1,1,'VIEW')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO portal_user_contracts(user_id,contract_id,permission) "
                    "VALUES(1,2,'VIEW')")
        self.db.rollback()

    def test_field_report_idempotency_and_scope(self):
        self.db.execute(
            "INSERT INTO field_reports(company_id,contract_id,report_date,"
            "progress_percent,client_report_id) VALUES(1,1,'2026-11-20',35,'k1')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO field_reports(company_id,contract_id,report_date,"
                    "progress_percent,client_report_id) VALUES(1,1,'2026-11-21',40,'k1')")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO field_reports(company_id,contract_id,report_date,"
                    "progress_percent,client_report_id) VALUES(1,2,'2026-11-20',35,'k2')")
        self.db.rollback()

    def test_field_sync_queue_unique_client_key(self):
        self.db.execute(
            "INSERT INTO field_sync_queue(entity_type,entity_id,operation,client_key) "
            "VALUES('field_report',1,'CREATE','same-key')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO field_sync_queue(entity_type,entity_id,operation,client_key) "
                    "VALUES('field_report',2,'CREATE','same-key')")
        self.db.rollback()
