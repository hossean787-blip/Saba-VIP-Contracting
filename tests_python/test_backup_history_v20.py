"""SQLite v20: durable backup/restore history inside the encrypted database."""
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


class BackupHistoryV20Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.executescript(SCHEMA)
        for sql in statements('operator_setting_migration.dart',
                              'operatorSettingV19Sql'):
            self.db.execute(sql)
        for sql in statements('backup_history_migration.dart',
                              'backupHistoryV20Sql'):
            self.db.execute(sql)
        self.db.execute('PRAGMA user_version=20')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def test_history_rows_are_validated(self):
        self.db.execute(
            "INSERT INTO backup_history(kind,happened_at,file_name,byte_size,"
            "sha256,schema_version) VALUES('BACKUP','2026-12-27T10:00:00Z',"
            "'a.svb',2048,?,20)", ('a' * 64,))
        self.db.commit()
        row = self.db.execute(
            "SELECT kind,file_name,byte_size,schema_version,rollback_kept "
            "FROM backup_history").fetchone()
        self.assertEqual(row, ('BACKUP', 'a.svb', 2048, 20, 0))
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO backup_history(kind,happened_at,file_name,"
                    "sha256,schema_version) VALUES('OTHER','x','b.svb',?,20)",
                    ('b' * 64,))
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "INSERT INTO backup_history(kind,happened_at,file_name,"
                    "sha256,schema_version) VALUES('BACKUP','x','c.svb','short',20)")
        self.db.rollback()

    def test_retention_keeps_newest_rows(self):
        for i in range(35):
            self.db.execute(
                "INSERT INTO backup_history(kind,happened_at,file_name,sha256,"
                "schema_version) VALUES('BACKUP',?,?,?,20)",
                ('2026-12-27T10:00:%02dZ' % i, 'f%d.svb' % i, 'c' * 64))
        self.db.execute(
            'DELETE FROM backup_history WHERE id NOT IN '
            '(SELECT id FROM backup_history ORDER BY id DESC LIMIT 30)')
        self.db.commit()
        count = self.db.execute('SELECT COUNT(*) FROM backup_history').fetchone()[0]
        newest = self.db.execute(
            'SELECT file_name FROM backup_history ORDER BY id DESC LIMIT 1'
        ).fetchone()[0]
        self.assertEqual(count, 30)
        self.assertEqual(newest, 'f34.svb')

    def test_v20_wired_in_store_and_backup_screen(self):
        store = (ROOT / 'lib/data/offline_store.dart').read_text(encoding='utf-8')
        self.assertIn('databaseVersion = 20', store)
        self.assertIn('upgradeBackupHistoryDatabase(db, oldVersion, newVersion)',
                      store)
        self.assertIn("tables.contains('backup_history')", store)
        self.assertIn('recordBackup', store)
        self.assertIn('recordRestore', store)
        screen = (ROOT / 'lib/screens/backup_screen.dart').read_text(encoding='utf-8')
        self.assertIn('recordBackup(', screen)
        self.assertIn('recordRestore(', screen)
        self.assertIn('backupHistory()', screen)


if __name__ == '__main__':
    unittest.main()
