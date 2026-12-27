"""SQLite v19: encrypted app settings and real operator name in audit."""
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


class OperatorSettingV19Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.executescript(SCHEMA)
        for sql in statements('operator_setting_migration.dart',
                              'operatorSettingV19Sql'):
            self.db.execute(sql)
        self.db.execute('PRAGMA user_version=19')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_settings_table_stores_and_updates_operator(self):
        self.db.execute(
            "INSERT INTO app_settings(key,value) VALUES('operator_name','مریم')")
        self.db.execute(
            "INSERT OR REPLACE INTO app_settings(key,value,updated_at)"
            " VALUES('operator_name','علی','2026-12-27T00:00:00Z')")
        self.db.commit()
        self.assertEqual(
            self.db.execute(
                "SELECT value FROM app_settings WHERE key='operator_name'")
            .fetchone(), ('علی',))
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO app_settings(key,value) VALUES('', 'x')")
        self.db.rollback()

    def test_audit_and_version_wired(self):
        store = (ROOT / 'lib/data/offline_store.dart').read_text(encoding='utf-8')
        self.assertIn('databaseVersion = 19', store)
        self.assertIn('upgradeOperatorSettingDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn("operatorNameKey = 'operator_name'", store)
        self.assertIn('effectiveActor', store)
        screen = (ROOT / 'lib/screens/about_privacy_screen.dart').read_text(
            encoding='utf-8')
        self.assertIn('setOperatorName', screen)
        self.assertIn('operatorName()', screen)


if __name__ == '__main__':
    unittest.main()
