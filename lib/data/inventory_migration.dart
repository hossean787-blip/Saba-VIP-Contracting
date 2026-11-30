import 'package:sqflite/sqflite.dart';

/// v11 -> v12: real warehouse, stock movements and purchase orders.
///
/// Quantities are stored as integer milli-units (1 unit = 1000) so the whole
/// system stays free of floating-point drift. Money stays integer RIAL.
/// Stock records are immutable; only draft purchase orders can be edited or
/// deleted, and receiving an order is a single atomic document.
const inventoryV12Sql = <String>[
  r'''CREATE TABLE warehouses (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 120),
    location TEXT,
    is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, name)
  )''',
  r'''CREATE TABLE inventory_items (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    code TEXT NOT NULL CHECK(length(trim(code)) BETWEEN 1 AND 40),
    name TEXT NOT NULL CHECK(length(trim(name)) BETWEEN 2 AND 200),
    unit TEXT NOT NULL CHECK(length(trim(unit)) BETWEEN 1 AND 20),
    category TEXT NOT NULL
      CHECK(category IN ('MATERIAL','EQUIPMENT','CONSUMABLE','OTHER')),
    min_stock_milli INTEGER NOT NULL DEFAULT 0 CHECK(min_stock_milli >= 0),
    is_active INTEGER NOT NULL DEFAULT 1 CHECK(is_active IN (0,1)),
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, code)
  )''',
  'CREATE INDEX idx_inventory_items_company ON inventory_items(company_id,name)',
  r'''CREATE TABLE purchase_orders (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    warehouse_id INTEGER NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    order_no TEXT NOT NULL CHECK(length(trim(order_no)) BETWEEN 1 AND 60),
    order_date TEXT NOT NULL,
    supplier_name TEXT NOT NULL CHECK(length(trim(supplier_name)) BETWEEN 2 AND 250),
    category_code TEXT NOT NULL CHECK(category_code IN
      ('materials','equipment_purchase','transport','equipment_rental','food','other')),
    status TEXT NOT NULL DEFAULT 'DRAFT'
      CHECK(status IN ('DRAFT','APPROVED','RECEIVED','CANCELLED')),
    memo TEXT,
    received_at TEXT,
    expense_id INTEGER REFERENCES expenses(id) ON DELETE RESTRICT,
    payment_id INTEGER REFERENCES payments(id) ON DELETE RESTRICT,
    created_at TEXT NOT NULL DEFAULT (datetime('now')),
    UNIQUE(company_id, order_no),
    CHECK(status != 'RECEIVED' OR
      (received_at IS NOT NULL AND expense_id IS NOT NULL))
  )''',
  'CREATE INDEX idx_purchase_orders_contract ON purchase_orders(contract_id,order_date)',
  r'''CREATE TABLE purchase_order_lines (
    id INTEGER PRIMARY KEY,
    order_id INTEGER NOT NULL REFERENCES purchase_orders(id) ON DELETE CASCADE,
    item_id INTEGER NOT NULL REFERENCES inventory_items(id) ON DELETE RESTRICT,
    quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0),
    unit_price_rial INTEGER NOT NULL CHECK(unit_price_rial > 0),
    UNIQUE(order_id, item_id)
  )''',
  r'''CREATE TABLE stock_movements (
    id INTEGER PRIMARY KEY,
    company_id INTEGER NOT NULL REFERENCES companies(id) ON DELETE RESTRICT,
    contract_id INTEGER NOT NULL REFERENCES contracts(id) ON DELETE RESTRICT,
    warehouse_id INTEGER NOT NULL REFERENCES warehouses(id) ON DELETE RESTRICT,
    item_id INTEGER NOT NULL REFERENCES inventory_items(id) ON DELETE RESTRICT,
    purchase_order_id INTEGER REFERENCES purchase_orders(id) ON DELETE RESTRICT,
    movement_date TEXT NOT NULL,
    direction TEXT NOT NULL CHECK(direction IN ('IN','OUT')),
    quantity_milli INTEGER NOT NULL CHECK(quantity_milli > 0),
    unit_cost_rial INTEGER NOT NULL DEFAULT 0 CHECK(unit_cost_rial >= 0),
    counterparty TEXT,
    reference_no TEXT,
    memo TEXT,
    created_at TEXT NOT NULL DEFAULT (datetime('now'))
  )''',
  'CREATE INDEX idx_stock_movements_item ON stock_movements(warehouse_id,item_id,movement_date)',
  r'''CREATE VIEW v_inventory_balances AS
    SELECT m.company_id, m.warehouse_id, m.item_id,
      SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli
               ELSE -m.quantity_milli END) AS balance_milli
    FROM stock_movements m
    GROUP BY m.company_id, m.warehouse_id, m.item_id''',
  r'''CREATE TRIGGER purchase_order_scope_guard BEFORE INSERT ON purchase_orders
  WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      JOIN warehouses w ON w.id = NEW.warehouse_id
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
        AND w.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'purchase order scope mismatch'); END''',
  r'''CREATE TRIGGER purchase_order_line_guard BEFORE INSERT ON purchase_order_lines
  WHEN NOT EXISTS (
      SELECT 1 FROM purchase_orders o
      JOIN inventory_items i ON i.id = NEW.item_id
      WHERE o.id = NEW.order_id AND o.status = 'DRAFT'
        AND i.company_id = o.company_id)
  BEGIN SELECT RAISE(ABORT,'purchase order line rejected'); END''',
  r'''CREATE TRIGGER purchase_order_line_delete_guard BEFORE DELETE ON purchase_order_lines
  WHEN EXISTS (SELECT 1 FROM purchase_orders o
               WHERE o.id = OLD.order_id AND o.status != 'DRAFT')
  BEGIN SELECT RAISE(ABORT,'received purchase order lines are immutable'); END''',
  r'''CREATE TRIGGER purchase_order_delete_guard BEFORE DELETE ON purchase_orders
  WHEN OLD.status != 'DRAFT'
  BEGIN SELECT RAISE(ABORT,'only draft purchase orders can be deleted'); END''',
  r'''CREATE TRIGGER purchase_order_status_guard BEFORE UPDATE OF status ON purchase_orders
  WHEN NOT ((OLD.status = 'DRAFT' AND NEW.status IN ('APPROVED','CANCELLED'))
         OR (OLD.status = 'APPROVED' AND NEW.status IN ('RECEIVED','CANCELLED')))
  BEGIN SELECT RAISE(ABORT,'invalid purchase order transition'); END''',
  r'''CREATE TRIGGER purchase_order_lock_guard BEFORE UPDATE ON purchase_orders
  WHEN OLD.status != 'DRAFT' AND (
       NEW.order_no != OLD.order_no OR NEW.order_date != OLD.order_date
    OR NEW.supplier_name != OLD.supplier_name
    OR NEW.contract_id != OLD.contract_id
    OR NEW.warehouse_id != OLD.warehouse_id
    OR NEW.category_code != OLD.category_code)
  BEGIN SELECT RAISE(ABORT,'approved purchase order is immutable'); END''',
  r'''CREATE TRIGGER stock_movement_scope_guard BEFORE INSERT ON stock_movements
  WHEN NOT EXISTS (
      SELECT 1 FROM contracts c
      JOIN warehouses w ON w.id = NEW.warehouse_id
      JOIN inventory_items i ON i.id = NEW.item_id
      WHERE c.id = NEW.contract_id AND c.company_id = NEW.company_id
        AND w.company_id = NEW.company_id AND i.company_id = NEW.company_id)
  BEGIN SELECT RAISE(ABORT,'stock movement scope mismatch'); END''',
  r'''CREATE TRIGGER stock_out_balance_guard BEFORE INSERT ON stock_movements
  WHEN NEW.direction = 'OUT' AND NEW.quantity_milli >
    COALESCE((SELECT SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli
                              ELSE -m.quantity_milli END)
      FROM stock_movements m
      WHERE m.item_id = NEW.item_id AND m.warehouse_id = NEW.warehouse_id),0)
  BEGIN SELECT RAISE(ABORT,'insufficient stock'); END''',
  r'''CREATE TRIGGER stock_movement_immutable BEFORE UPDATE ON stock_movements
  BEGIN SELECT RAISE(ABORT,'stock movement is immutable'); END''',
  r'''CREATE TRIGGER stock_movement_delete_guard BEFORE DELETE ON stock_movements
  BEGIN SELECT RAISE(ABORT,'stock movement is immutable'); END''',
];

Future<void> upgradeInventoryDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 12 && newVersion >= 12) {
    for (final sql in inventoryV12Sql) {
      await db.execute(sql);
    }
  }
}
