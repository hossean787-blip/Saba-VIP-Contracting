"""SQLite v18: sales, payroll, asset and HSE records in the encrypted DB."""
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


class ModuleRecordsV18Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        for sql in statements('module_records_migration.dart',
                              'moduleRecordsV18Sql'):
            self.db.execute(sql)
        self.db.execute('PRAGMA user_version=19')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_tables_exist_and_accept_large_rial_amounts(self):
        self.db.execute(
            "INSERT INTO commercial_invoices(id,customer,amount_rial,date,paid)"
            " VALUES(1,'مشتری',50000000000,'2026-12-01',1)")
        self.db.execute(
            "INSERT INTO commercial_payroll(id,employee,amount_rial,month)"
            " VALUES(1,'کارمند',9000000,'2026-12')")
        self.db.execute(
            "INSERT INTO commercial_assets(id,name,cost_rial,acquired_date)"
            " VALUES(1,'لودر',50000000000,'2026-01-15')")
        self.db.execute(
            "INSERT INTO commercial_hse_incidents(id,date,type,severity,"
            "description,location) VALUES(1,'2026-12-02','NEAR_MISS','HIGH',"
            "'سقوط مصالح','کارگاه ۱')")
        self.db.commit()
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM commercial_invoices')
            .fetchone(), (50000000000,))
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (19,))

    def test_invalid_money_and_enum_values_are_rejected(self):
        cases = [
            "INSERT INTO commercial_invoices(id,customer,amount_rial,date)"
            " VALUES(1,'x',-1,'2026-12-01')",
            "INSERT INTO commercial_invoices(id,customer,amount_rial,date,paid)"
            " VALUES(1,'x',10,'2026-12-01',2)",
            "INSERT INTO commercial_payroll(id,employee,amount_rial,month,paid)"
            " VALUES(1,'x',10,'2026-12',5)",
            "INSERT INTO commercial_assets(id,name,cost_rial,acquired_date)"
            " VALUES(1,'x',-5,'2026-01-01')",
            "INSERT INTO commercial_hse_incidents(id,date,type,severity,"
            "description) VALUES(1,'2026-12-01','INCIDENT','UNKNOWN','x')",
            "INSERT INTO commercial_hse_incidents(id,date,type,severity,"
            "description) VALUES(1,'2026-12-01','BAD','LOW','x')",
        ]
        for sql in cases:
            with self.assertRaises(sqlite3.IntegrityError, msg=sql):
                with self.db:
                    self.db.execute(sql)
            self.db.rollback()

    def test_database_version_and_hooks_registered(self):
        store = (ROOT / 'lib/data/offline_store.dart').read_text(encoding='utf-8')
        self.assertIn('databaseVersion = 19', store)
        self.assertIn('upgradeModuleRecordsDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn('commercial_hse_incidents', store)

    def test_module_stores_do_not_use_plaintext_preferences(self):
        for name in ('commercial_modules.dart', 'hse_store.dart'):
            code = (ROOT / 'lib/modules' / name).read_text(encoding='utf-8')
            self.assertNotIn('shared_preferences', code, name)
            self.assertIn('sqflite', code, name)
        screen = (ROOT / 'lib/screens/commercial_modules_screen.dart').read_text(
            encoding='utf-8')
        self.assertNotIn('CommercialModuleStore()', screen)
        self.assertNotIn('HseStore()', screen)


if __name__ == '__main__':
    unittest.main()
