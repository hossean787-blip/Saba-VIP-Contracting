"""SQLite v12 warehouse, stock and purchase-order guards."""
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
]


class InventoryV12Tests(unittest.TestCase):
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
        self.db.execute('PRAGMA user_version=12')
        self.db.commit()

    def tearDown(self):
        self.db.close()

    def scope(self):
        self.db.execute(
            "INSERT INTO warehouses(id,company_id,name) VALUES(1,1,'W1'),(2,2,'W2')")
        self.db.execute(
            "INSERT INTO inventory_items(id,company_id,code,name,unit,category)"
            " VALUES(1,1,'C','Cement','bag','MATERIAL'),"
            "(2,2,'X','Other','pc','OTHER')")
        self.db.commit()

    def inbound(self, quantity=1000, warehouse=1, item=1, contract=1):
        self.db.execute(
            "INSERT INTO stock_movements(company_id,contract_id,warehouse_id,"
            "item_id,movement_date,direction,quantity_milli,unit_cost_rial)"
            " VALUES(1,?,?,?,'2026-11-30','IN',?,1000)",
            (contract, warehouse, item, quantity))
        self.db.commit()

    def test_schema_keeps_prior_contract_data(self):
        self.assertEqual(
            self.db.execute('SELECT amount_rial FROM contracts WHERE id=1')
            .fetchone(), (5000000,))
        self.assertEqual(
            self.db.execute('PRAGMA user_version').fetchone(), (12,))

    def test_stock_out_cannot_exceed_balance(self):
        self.scope()
        self.inbound(3000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO stock_movements(company_id,contract_id,"
                "warehouse_id,item_id,movement_date,direction,quantity_milli)"
                " VALUES(1,1,1,1,'2026-12-01','OUT',4000)")
        self.db.rollback()
        self.db.execute(
            "INSERT INTO stock_movements(company_id,contract_id,warehouse_id,"
            "item_id,movement_date,direction,quantity_milli)"
            " VALUES(1,1,1,1,'2026-12-01','OUT',3000)")
        self.db.commit()
        self.assertEqual(
            self.db.execute(
                'SELECT balance_milli FROM v_inventory_balances'
                ' WHERE item_id=1').fetchone(), (0,))

    def test_cross_company_stock_is_rejected(self):
        self.scope()
        with self.assertRaises(sqlite3.IntegrityError):
            self.inbound(item=2)
        with self.assertRaises(sqlite3.IntegrityError):
            self.inbound(warehouse=2)

    def test_stock_movements_are_immutable(self):
        self.scope()
        self.inbound(1000)
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "UPDATE stock_movements SET quantity_milli=5 WHERE id=1")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute('DELETE FROM stock_movements WHERE id=1')
        self.db.rollback()

    def test_purchase_order_transitions_and_locks(self):
        self.scope()
        self.db.execute(
            "INSERT INTO purchase_orders(id,company_id,contract_id,"
            "warehouse_id,order_no,order_date,supplier_name,category_code)"
            " VALUES(1,1,1,1,'PO-1','2026-11-30','Supplier','materials')")
        self.db.execute(
            "INSERT INTO purchase_order_lines(order_id,item_id,"
            "quantity_milli,unit_price_rial) VALUES(1,1,2000,150000)")
        self.db.commit()
        # Lines can only be added to a draft order.
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE purchase_orders SET status='APPROVED' WHERE id=1")
                self.db.execute(
                    "INSERT INTO purchase_order_lines(order_id,item_id,"
                    "quantity_milli,unit_price_rial) VALUES(1,1,1,1)")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE purchase_orders SET status='RECEIVED' WHERE id=1")
        self.db.rollback()
        with self.db:
            self.db.execute(
                "UPDATE purchase_orders SET status='APPROVED' WHERE id=1")
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE purchase_orders SET supplier_name='Other' WHERE id=1")
        self.db.rollback()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute('DELETE FROM purchase_orders WHERE id=1')
        self.db.rollback()

    def test_received_order_requires_expense_and_blocks_second_receipt(self):
        self.scope()
        self.db.execute(
            "INSERT INTO purchase_orders(id,company_id,contract_id,"
            "warehouse_id,order_no,order_date,supplier_name,category_code,"
            "status) VALUES(1,1,1,1,'PO-2','2026-11-30','Supplier',"
            "'materials','APPROVED')")
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE purchase_orders SET status='RECEIVED',"
                    "received_at='2026-12-01' WHERE id=1")
        self.db.rollback()
        self.db.execute(
            "INSERT INTO expenses(id,contract_id,expense_date,category,"
            "amount_rial) VALUES(1,1,'2026-12-01','Materials',2000)")
        self.db.commit()
        with self.db:
            self.db.execute(
                "UPDATE purchase_orders SET status='RECEIVED',"
                "received_at='2026-12-01',expense_id=1 WHERE id=1")
        with self.assertRaises(sqlite3.IntegrityError):
            with self.db:
                self.db.execute(
                    "UPDATE purchase_orders SET status='CANCELLED' WHERE id=1")
        self.db.rollback()

    def test_purchase_order_scope_must_match_company(self):
        self.scope()
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute(
                "INSERT INTO purchase_orders(company_id,contract_id,"
                "warehouse_id,order_no,order_date,supplier_name,category_code)"
                " VALUES(1,2,1,'PO-X','2026-11-30','Supplier','materials')")
        self.db.rollback()


if __name__ == '__main__':
    unittest.main()
