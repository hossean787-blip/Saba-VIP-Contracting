"""SQLite v14 project-budget migration, scope and immutability tests."""
import pathlib
import sqlite3
import unittest

from test_enterprise_v13 import MIGRATIONS as PREVIOUS_MIGRATIONS
from test_enterprise_v13 import statements as migration_statements

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCHEMA = (ROOT / 'assets/db/schema.sql').read_text(encoding='utf-8')
MIGRATIONS = PREVIOUS_MIGRATIONS + [
    ('budget_migration.dart', 'budgetV14Sql'),
]


class BudgetV14Tests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.execute('PRAGMA foreign_keys=ON')
        self.db.executescript(SCHEMA)
        self.db.executemany(
            "INSERT INTO companies(id,name) VALUES(?,?)",
            [(1, 'C1'), (2, 'C2')])
        self.db.executemany(
            "INSERT INTO parties(id,company_id,full_name,type)"
            " VALUES (?,?,'Holder','COMPANY')", [(1, 1), (2, 2)])
        self.db.executemany(
            "INSERT INTO contracts(id,company_id,contract_no,title,"
            "employer_party_id,contractor_party_id,start_date,amount_rial)"
            " VALUES (?,?,?,'Project',?,?,'2026-11-01',5000000)",
            [(1, 1, 'A', 1, 1), (2, 2, 'B', 2, 2)])
        for filename, variable in MIGRATIONS:
            for sql in migration_statements(filename, variable):
                self.db.execute(sql)
        self.db.execute('PRAGMA user_version=14')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def create_budget(self, **overrides):
        values = {
            'company_id': 1,
            'contract_id': 1,
            'category_code': 'materials',
            'title': 'بودجه مصالح',
            'budget_rial': 1000000,
            'period_start': '2026-11-01',
            'period_end': '2026-11-30',
        }
        values.update(overrides)
        columns = ','.join(values)
        placeholders = ','.join('?' for _ in values)
        return self.db.execute(
            f"INSERT INTO contract_budgets ({columns}) VALUES ({placeholders})",
            tuple(values.values())).lastrowid

    def test_v14_migration_preserves_contracts_and_adds_tables(self):
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (14,))
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        names = {row[0] for row in self.db.execute(
            "SELECT name FROM sqlite_master WHERE type='table'")}
        self.assertTrue({'contract_budgets', 'contract_budget_events'} <= names)

    def test_budget_is_company_and_contract_scoped(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.create_budget(company_id=1, contract_id=2)
        with self.assertRaises(sqlite3.IntegrityError):
            self.create_budget(company_id=2, contract_id=1)

    def test_invalid_amount_and_period_are_rejected(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.create_budget(budget_rial=0)
        with self.assertRaises(sqlite3.IntegrityError):
            self.create_budget(period_start='2026-12-01',
                               period_end='2026-11-01')

    def test_duplicate_category_period_is_rejected(self):
        self.create_budget()
        with self.assertRaises(sqlite3.IntegrityError):
            self.create_budget(title='بودجه تکراری')

    def test_approval_locks_budget_and_close_is_audited(self):
        budget_id = self.create_budget()
        self.db.execute(
            "UPDATE contract_budgets SET status='APPROVED',"
            "approved_at='2026-11-30T10:00:00' WHERE id=?",
            (budget_id,))
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_budgets SET budget_rial=2000000 WHERE id=?",
                (budget_id,))
        self.db.rollback()
        self.db.execute(
            "UPDATE contract_budgets SET status='CLOSED' WHERE id=?",
            (budget_id,))
        self.db.commit()
        events = self.db.execute(
            "SELECT event_type FROM contract_budget_events "
            "WHERE budget_id=? ORDER BY id", (budget_id,)).fetchall()
        self.assertEqual(events, [('CREATED',), ('APPROVED',), ('CLOSED',)])

    def test_draft_scope_and_status_transition_fields_are_guarded(self):
        budget_id = self.create_budget()
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_budgets SET company_id=2 WHERE id=?",
                (budget_id,))
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_budgets SET status='APPROVED',"
                "approved_at='2026-11-30',budget_rial=2000000 WHERE id=?",
                (budget_id,))
        self.db.rollback()

    def test_invalid_state_transition_and_history_mutation_are_rejected(self):
        budget_id = self.create_budget()
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_budgets SET status='CLOSED' WHERE id=?",
                (budget_id,))
        self.db.rollback()
        event_id = self.db.execute(
            "SELECT id FROM contract_budget_events WHERE budget_id=?",
            (budget_id,)).fetchone()[0]
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE contract_budget_events SET note='tampered' WHERE id=?",
                (event_id,))
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "DELETE FROM contract_budget_events WHERE id=?", (event_id,))
        self.db.rollback()


if __name__ == '__main__':
    unittest.main()
