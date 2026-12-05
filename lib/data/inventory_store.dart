import 'package:sqflite/sqflite.dart';
import '../finance/expense_catalog.dart';
import '../finance/payment_method.dart';
import '../inventory/inventory_model.dart';
import 'gl_posting.dart';
import 'offline_store.dart';

class InventoryBalance {
  const InventoryBalance({
    required this.itemId,
    required this.code,
    required this.name,
    required this.unit,
    required this.category,
    required this.balanceMilli,
    required this.minStockMilli,
  });
  final int itemId, balanceMilli, minStockMilli;
  final String code, name, unit;
  final ItemCategory category;

  bool get belowMinimum => balanceMilli < minStockMilli;
}

class PurchaseOrderView {
  const PurchaseOrderView({
    required this.id,
    required this.orderNo,
    required this.date,
    required this.supplierName,
    required this.status,
    required this.totalRial,
    required this.contractTitle,
    required this.warehouseName,
    required this.lines,
    this.expenseId,
  });
  final int id, totalRial;
  final String orderNo, date, supplierName, contractTitle, warehouseName;
  final PurchaseStatus status;
  final int? expenseId;
  final List<PurchaseOrderLineView> lines;
}

class PurchaseOrderLineView {
  const PurchaseOrderLineView(
      {required this.itemName,
      required this.unit,
      required this.quantityMilli,
      required this.unitPriceRial,
      required this.totalRial});
  final String itemName, unit;
  final int quantityMilli, unitPriceRial, totalRial;
}

class InventorySnapshot {
  const InventorySnapshot({
    required this.items,
    required this.warehouses,
    required this.movements,
    required this.orders,
  });
  final List<InventoryBalance> items;
  final List<Map<String, Object?>> warehouses;
  final List<Map<String, Object?>> movements;
  final List<PurchaseOrderView> orders;
}

/// Warehouse and purchasing vertical slice. Every multi-table write runs in
/// one SQLite transaction; stock and purchase documents are append-only.
extension InventoryStore on OfflineStore {
  Future<int> addWarehouse(int companyId,
      {required String name, String location = ''}) async {
    if (name.trim().length < 2) throw ArgumentError('نام انبار الزامی است.');
    try {
      return await db.insert('warehouses', {
        'company_id': companyId,
        'name': name.trim(),
        'location': location.trim().isEmpty ? null : location.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('انباری با همین نام در این شرکت وجود دارد.');
      }
      rethrow;
    }
  }

  Future<int> addInventoryItem(
    int companyId, {
    required String code,
    required String name,
    required String unit,
    required ItemCategory category,
    int minStockMilli = 0,
  }) async {
    if (code.trim().isEmpty || code.trim().length > 40) {
      throw ArgumentError('کد کالا الزامی و حداکثر ۴۰ نویسه است.');
    }
    if (name.trim().length < 2) throw ArgumentError('نام کالا الزامی است.');
    if (unit.trim().isEmpty || unit.trim().length > 20) {
      throw ArgumentError('واحد کالا الزامی است.');
    }
    if (minStockMilli < 0) throw ArgumentError('حداقل موجودی معتبر نیست.');
    try {
      return await db.insert('inventory_items', {
        'company_id': companyId,
        'code': code.trim(),
        'name': name.trim(),
        'unit': unit.trim(),
        'category': category.code,
        'min_stock_milli': minStockMilli,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('کدی با همین شماره برای کالا ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<int> addStockMovement(
    int companyId,
    int contractId, {
    required int warehouseId,
    required int itemId,
    required StockDirection direction,
    required int quantityMilli,
    required String date,
    int unitCostRial = 0,
    String counterparty = '',
    String referenceNo = '',
    String? memo,
  }) async {
    if (quantityMilli <= 0)
      throw ArgumentError('مقدار جابجایی باید مثبت باشد.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ جابجایی معتبر نیست.');
    }
    if (unitCostRial < 0) throw ArgumentError('بهای واحد معتبر نیست.');
    if (direction == StockDirection.inbound && unitCostRial == 0) {
      throw ArgumentError('برای ورود کالا بهای واحد را ثبت کنید.');
    }
    return db.transaction((txn) async {
      final scope = await txn.rawQuery('''
        SELECT c.id FROM contracts c
        JOIN warehouses w ON w.id=? AND w.company_id=c.company_id
        JOIN inventory_items i ON i.id=? AND i.company_id=c.company_id
        WHERE c.id=? AND c.company_id=? LIMIT 1
      ''', [warehouseId, itemId, contractId, companyId]);
      if (scope.isEmpty) {
        throw ArgumentError('انبار، کالا یا قرارداد در این شرکت پیدا نشد.');
      }
      if (direction == StockDirection.outbound) {
        final rows = await txn.rawQuery('''
          SELECT COALESCE(SUM(CASE WHEN direction='IN' THEN quantity_milli
                                   ELSE -quantity_milli END),0) AS balance
          FROM stock_movements WHERE item_id=? AND warehouse_id=?
        ''', [itemId, warehouseId]);
        if ((rows.first['balance'] as int) < quantityMilli) {
          throw ArgumentError('موجودی انبار برای این خروج کافی نیست.');
        }
      }
      return txn.insert('stock_movements', {
        'company_id': companyId,
        'contract_id': contractId,
        'warehouse_id': warehouseId,
        'item_id': itemId,
        'movement_date': date.trim(),
        'direction': direction.code,
        'quantity_milli': quantityMilli,
        'unit_cost_rial': unitCostRial,
        'counterparty':
            counterparty.trim().isEmpty ? null : counterparty.trim(),
        'reference_no': referenceNo.trim().isEmpty ? null : referenceNo.trim(),
        'memo': memo?.trim(),
      });
    });
  }

  Future<int> createPurchaseOrder(
    int companyId,
    int contractId, {
    required String orderNo,
    required String date,
    required int warehouseId,
    required String supplierName,
    required String categoryCode,
    required List<PurchaseLineDraft> lines,
    String? memo,
  }) async {
    final problem = validatePurchaseOrder(
      orderNo: orderNo,
      date: date,
      supplierName: supplierName,
      categoryCode: categoryCode,
      lines: lines,
    );
    if (problem != null) throw ArgumentError(problem);
    final total = purchaseOrderTotal(lines);
    if (total <= 0) throw ArgumentError('جمع سفارش خرید معتبر نیست.');
    try {
      return await db.transaction((txn) async {
        final scope = await txn.rawQuery('''
          SELECT 1 FROM contracts c
          JOIN warehouses w ON w.id=? AND w.company_id=c.company_id
          WHERE c.id=? AND c.company_id=? LIMIT 1
        ''', [warehouseId, contractId, companyId]);
        if (scope.isEmpty) {
          throw ArgumentError('قرارداد یا انبار سفارش معتبر نیست.');
        }
        final items = await txn.query('inventory_items',
            columns: ['id'],
            where:
                'company_id=? AND id IN (${List.filled(lines.length, '?').join(',')})',
            whereArgs: [companyId, ...lines.map((line) => line.itemId)]);
        if (items.length != lines.length) {
          throw ArgumentError('یک یا چند کالای سفارش معتبر نیست.');
        }
        final orderId = await txn.insert('purchase_orders', {
          'company_id': companyId,
          'contract_id': contractId,
          'warehouse_id': warehouseId,
          'order_no': orderNo.trim(),
          'order_date': date.trim(),
          'supplier_name': supplierName.trim(),
          'category_code': categoryCode,
          'memo': memo?.trim(),
        });
        for (final line in lines) {
          await txn.insert('purchase_order_lines', {
            'order_id': orderId,
            'item_id': line.itemId,
            'quantity_milli': line.quantityMilli,
            'unit_price_rial': line.unitPriceRial,
          });
        }
        return orderId;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره سفارش خرید تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> approvePurchaseOrder(int companyId, int orderId) =>
      _changePurchaseStatus(companyId, orderId, PurchaseStatus.approved);

  Future<void> cancelPurchaseOrder(int companyId, int orderId) =>
      _changePurchaseStatus(companyId, orderId, PurchaseStatus.cancelled);

  Future<void> _changePurchaseStatus(
      int companyId, int orderId, PurchaseStatus target) async {
    final count = await db.update('purchase_orders', {'status': target.code},
        where: 'id=? AND company_id=?', whereArgs: [orderId, companyId]);
    if (count != 1) throw StateError('سفارش خرید در این شرکت پیدا نشد.');
  }

  /// Receive one purchase order: stock in for every line, one recognised
  /// purchase expense, and an optional real payment allocated to it.
  Future<int> receivePurchaseOrder(
    int companyId,
    int orderId, {
    required String date,
    int paidRial = 0,
    String paymentMethod = 'TRANSFER',
    String? memo,
  }) async {
    if (paidRial < 0) throw ArgumentError('مبلغ پرداخت معتبر نیست.');
    if (paidRial > 0) {
      final problem = validatePaymentMethod(paymentMethod);
      if (problem != null) throw ArgumentError(problem);
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ دریافت سفارش معتبر نیست.');
    }
    return db.transaction((txn) async {
      final orders = await txn.query('purchase_orders',
          where: 'id=? AND company_id=?', whereArgs: [orderId, companyId]);
      if (orders.isEmpty) throw StateError('سفارش خرید پیدا نشد.');
      final order = orders.single;
      if (order['status'] != 'APPROVED') {
        throw StateError('فقط سفارش تأییدشده قابل دریافت است.');
      }
      final lineRows = await txn.rawQuery('''
        SELECT l.item_id, l.quantity_milli, l.unit_price_rial,
          i.name AS item_name, i.unit
        FROM purchase_order_lines l
        JOIN inventory_items i ON i.id=l.item_id
        WHERE l.order_id=? ORDER BY l.id
      ''', [orderId]);
      if (lineRows.isEmpty) throw StateError('ردیف کالای سفارش موجود نیست.');
      final lines = [
        for (final row in lineRows)
          PurchaseLineDraft(
            itemId: row['item_id'] as int,
            quantityMilli: row['quantity_milli'] as int,
            unitPriceRial: row['unit_price_rial'] as int,
          ),
      ];
      final total = purchaseOrderTotal(lines);
      if (paidRial > total) {
        throw ArgumentError('پرداخت از مبلغ سفارش بیشتر است.');
      }
      final contractId = order['contract_id'] as int;
      final warehouseId = order['warehouse_id'] as int;
      final categoryCode = order['category_code'].toString();
      final supplier = order['supplier_name'].toString();
      final orderNo = order['order_no'].toString();
      final detail = ExpenseDetail(
        categoryCode: categoryCode,
        detailTitle: 'خرید انبار — سفارش $orderNo',
        counterpartyName: supplier,
      );
      final problem = detail.validate();
      if (problem != null) throw ArgumentError(problem);
      final expenseId = await txn.insert('expenses', {
        'contract_id': contractId,
        'expense_date': date.trim(),
        'category': detail.categoryTitle,
        'category_code': categoryCode,
        'detail_title': 'خرید انبار — سفارش $orderNo',
        'counterparty_name': supplier,
        'amount_rial': total,
        'memo': (memo ?? '').trim().isEmpty
            ? 'تحویل سفارش خرید $orderNo'
            : memo!.trim(),
      });
      int? paymentId;
      if (paidRial > 0) {
        paymentId = await txn.insert('payments', {
          'contract_id': contractId,
          'payment_date': date.trim(),
          'amount_rial': paidRial,
          'payment_method': paymentMethod,
          'memo': 'پرداخت سفارش خرید $orderNo',
        });
        await txn.insert('expense_payment_allocations', {
          'expense_id': expenseId,
          'payment_id': paymentId,
          'amount_rial': paidRial,
        });
      }
      await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'EXPENSE', sourceId: expenseId);
      if (paymentId != null) {
        await GlPoster.postLegacyDocument(txn,
            companyId: companyId, sourceType: 'PAYMENT', sourceId: paymentId);
      }
      for (final row in lineRows) {
        await txn.insert('stock_movements', {
          'company_id': companyId,
          'contract_id': contractId,
          'warehouse_id': warehouseId,
          'item_id': row['item_id'],
          'purchase_order_id': orderId,
          'movement_date': date.trim(),
          'direction': 'IN',
          'quantity_milli': row['quantity_milli'],
          'unit_cost_rial': row['unit_price_rial'],
          'counterparty': supplier,
          'reference_no': orderNo,
          'memo': 'رسید سفارش خرید $orderNo',
        });
      }
      final updated = await txn.update(
          'purchase_orders',
          {
            'status': 'RECEIVED',
            'received_at': date.trim(),
            'expense_id': expenseId,
            'payment_id': paymentId,
          },
          where: 'id=? AND status=?',
          whereArgs: [orderId, 'APPROVED']);
      if (updated != 1) throw StateError('دریافت سفارش انجام نشد.');
      return expenseId;
    });
  }

  /// Transfer stock between two warehouses of the same company. Creates an
  /// immutable OUT movement at the source and an IN movement at the destination.
  Future<List<int>> transferStock(
    int companyId,
    int contractId, {
    required int fromWarehouseId,
    required int toWarehouseId,
    required int itemId,
    required int quantityMilli,
    required String date,
    String memo = '',
  }) async {
    if (quantityMilli <= 0) {
      throw ArgumentError('مقدار جابجایی باید مثبت باشد.');
    }
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ جابجایی معتبر نیست.');
    }
    if (fromWarehouseId == toWarehouseId) {
      throw ArgumentError('انبار مبدأ و مقصد یکسان نمی‌تواند باشد.');
    }
    return db.transaction((txn) async {
      final scope = await txn.rawQuery('''
        SELECT 1 FROM contracts c
        JOIN warehouses w1 ON w1.id=? AND w1.company_id=c.company_id
        JOIN warehouses w2 ON w2.id=? AND w2.company_id=c.company_id
        JOIN inventory_items i ON i.id=? AND i.company_id=c.company_id
        WHERE c.id=? AND c.company_id=? LIMIT 1
      ''', [fromWarehouseId, toWarehouseId, itemId, contractId, companyId]);
      if (scope.isEmpty) {
        throw ArgumentError('انبار، کالا یا قرارداد در این شرکت پیدا نشد.');
      }
      final rows = await txn.rawQuery('''
        SELECT COALESCE(SUM(CASE WHEN direction='IN' THEN quantity_milli
                                 ELSE -quantity_milli END),0) AS balance
        FROM stock_movements WHERE item_id=? AND warehouse_id=?
      ''', [itemId, fromWarehouseId]);
      if ((rows.first['balance'] as int) < quantityMilli) {
        throw ArgumentError('موجودی انبار مبدأ برای این جابجایی کافی نیست.');
      }
      final outId = await txn.insert('stock_movements', {
        'company_id': companyId,
        'contract_id': contractId,
        'warehouse_id': fromWarehouseId,
        'item_id': itemId,
        'movement_date': date.trim(),
        'direction': 'OUT',
        'quantity_milli': quantityMilli,
        'unit_cost_rial': 0,
        'counterparty': 'TRANSFER',
        'reference_no': 'TRF-$date',
        'memo': memo.trim().isEmpty ? 'حواله بین انبارها' : memo.trim(),
      });
      final inId = await txn.insert('stock_movements', {
        'company_id': companyId,
        'contract_id': contractId,
        'warehouse_id': toWarehouseId,
        'item_id': itemId,
        'movement_date': date.trim(),
        'direction': 'IN',
        'quantity_milli': quantityMilli,
        'unit_cost_rial': 0,
        'counterparty': 'TRANSFER',
        'reference_no': 'TRF-$date',
        'memo': memo.trim().isEmpty ? 'حواله بین انبارها' : memo.trim(),
      });
      return [outId, inId];
    });
  }

  /// Return a received purchase order: creates OUT movements for every line.
  Future<int> returnPurchaseOrder(
    int companyId,
    int orderId, {
    required String date,
    String memo = '',
  }) async {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ برگشت معتبر نیست.');
    }
    return db.transaction((txn) async {
      final orders = await txn.query('purchase_orders',
          where: 'id=? AND company_id=?', whereArgs: [orderId, companyId]);
      if (orders.isEmpty) throw StateError('سفارش خرید پیدا نشد.');
      final order = orders.single;
      if (order['status'] != 'RECEIVED') {
        throw StateError('فقط سفارش دریافت‌شده قابل برگشت است.');
      }
      final lineRows = await txn.rawQuery('''
        SELECT l.item_id, l.quantity_milli, o.warehouse_id, o.contract_id,
          i.name AS item_name
        FROM purchase_order_lines l
        JOIN purchase_orders o ON o.id=l.order_id
        JOIN inventory_items i ON i.id=l.item_id
        WHERE l.order_id=? ORDER BY l.id
      ''', [orderId]);
      if (lineRows.isEmpty) throw StateError('ردیف کالای سفارش موجود نیست.');
      final contractId = order['contract_id'] as int;
      final warehouseId = order['warehouse_id'] as int;
      final orderNo = order['order_no'].toString();
      var count = 0;
      for (final row in lineRows) {
        await txn.insert('stock_movements', {
          'company_id': companyId,
          'contract_id': contractId,
          'warehouse_id': warehouseId,
          'item_id': row['item_id'],
          'purchase_order_id': orderId,
          'movement_date': date.trim(),
          'direction': 'OUT',
          'quantity_milli': row['quantity_milli'],
          'unit_cost_rial': 0,
          'counterparty': order['supplier_name'],
          'reference_no': orderNo,
          'memo':
              memo.trim().isEmpty ? 'برگشت سفارش خرید $orderNo' : memo.trim(),
        });
        count++;
      }
      return count;
    });
  }

  Future<int> createPurchaseRequest(
    int companyId,
    int contractId, {
    required int warehouseId,
    required String requestNo,
    required String date,
    required List<PurchaseLineDraft> lines,
    String? memo,
  }) async {
    if (requestNo.trim().isEmpty)
      throw ArgumentError('شماره درخواست خرید الزامی است.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ درخواست خرید معتبر نیست.');
    }
    if (lines.isEmpty)
      throw ArgumentError('درخواست خرید بدون ردیف معتبر نیست.');
    try {
      return await db.transaction((txn) async {
        final scope = await txn.rawQuery('''
          SELECT 1 FROM contracts c
          JOIN warehouses w ON w.id=? AND w.company_id=c.company_id
          WHERE c.id=? AND c.company_id=? LIMIT 1
        ''', [warehouseId, contractId, companyId]);
        if (scope.isEmpty) throw ArgumentError('قرارداد یا انبار معتبر نیست.');
        final items = await txn.query('inventory_items',
            columns: ['id'],
            where:
                'company_id=? AND id IN (${List.filled(lines.length, '?').join(',')})',
            whereArgs: [companyId, ...lines.map((line) => line.itemId)]);
        if (items.length != lines.length) {
          throw ArgumentError('یک یا چند کالای درخواست معتبر نیست.');
        }
        final id = await txn.insert('purchase_requests', {
          'company_id': companyId,
          'contract_id': contractId,
          'warehouse_id': warehouseId,
          'request_no': requestNo.trim(),
          'request_date': date.trim(),
          'memo': memo?.trim(),
        });
        for (final line in lines) {
          await txn.insert('purchase_request_lines', {
            'request_id': id,
            'item_id': line.itemId,
            'quantity_milli': line.quantityMilli,
          });
        }
        return id;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره درخواست خرید تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> approvePurchaseRequest(int companyId, int requestId) async {
    final count = await db.update('purchase_requests', {'status': 'APPROVED'},
        where: 'id=? AND company_id=? AND status=?',
        whereArgs: [requestId, companyId, 'DRAFT']);
    if (count != 1) throw StateError('درخواست خرید قابل تأیید نیست.');
  }

  Future<int> convertPurchaseRequest(
    int companyId,
    int requestId, {
    required String orderNo,
    required String supplierName,
    required String categoryCode,
    required String date,
    required Map<int, int> unitPricesRial,
  }) async {
    return db.transaction((txn) async {
      final rows = await txn.query('purchase_requests',
          where: 'id=? AND company_id=?',
          whereArgs: [requestId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('درخواست خرید پیدا نشد.');
      final request = rows.first;
      if (request['status'] != 'APPROVED') {
        throw StateError('فقط درخواست تأییدشده قابل تبدیل است.');
      }
      final lineRows = await txn.query('purchase_request_lines',
          where: 'request_id=?', whereArgs: [requestId]);
      final lines = [
        for (final row in lineRows)
          PurchaseLineDraft(
            itemId: row['item_id'] as int,
            quantityMilli: row['quantity_milli'] as int,
            unitPriceRial: unitPricesRial[row['item_id']] ?? 0,
          ),
      ];
      if (lines.any((line) => line.unitPriceRial <= 0)) {
        throw ArgumentError('برای همه ردیف‌ها بهای واحد معتبر لازم است.');
      }
      final orderId = await txn.insert('purchase_orders', {
        'company_id': companyId,
        'contract_id': request['contract_id'],
        'warehouse_id': request['warehouse_id'],
        'order_no': orderNo.trim(),
        'order_date': date.trim(),
        'supplier_name': supplierName.trim(),
        'category_code': categoryCode,
        'memo': 'ایجاد از درخواست خرید ${request['request_no']}',
      });
      for (final line in lines) {
        await txn.insert('purchase_order_lines', {
          'order_id': orderId,
          'item_id': line.itemId,
          'quantity_milli': line.quantityMilli,
          'unit_price_rial': line.unitPriceRial,
        });
      }
      await txn.update('purchase_requests',
          {'status': 'ORDERED', 'purchase_order_id': orderId},
          where: 'id=? AND company_id=?', whereArgs: [requestId, companyId]);
      return orderId;
    });
  }

  Future<InventorySnapshot> inventorySnapshot(int companyId) async {
    final itemRows = await db.rawQuery('''
      SELECT i.*, COALESCE((
        SELECT SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli
                        ELSE -m.quantity_milli END)
        FROM stock_movements m WHERE m.item_id=i.id),0) AS balance_milli
      FROM inventory_items i
      WHERE i.company_id=? ORDER BY i.name
    ''', [companyId]);
    final warehouses = await db.query('warehouses',
        where: 'company_id=? AND is_active=1',
        whereArgs: [companyId],
        orderBy: 'name');
    final movements = await db.rawQuery('''
      SELECT m.*, i.name AS item_name, i.unit, w.name AS warehouse_name,
        c.title AS contract_title, c.contract_no
      FROM stock_movements m
      JOIN inventory_items i ON i.id=m.item_id
      JOIN warehouses w ON w.id=m.warehouse_id
      JOIN contracts c ON c.id=m.contract_id
      WHERE m.company_id=?
      ORDER BY m.movement_date DESC, m.id DESC LIMIT 300
    ''', [companyId]);
    final orderRows = await db.rawQuery('''
      SELECT o.*, c.title AS contract_title, c.contract_no,
        w.name AS warehouse_name, COALESCE((
          SELECT SUM((l.quantity_milli*l.unit_price_rial + 500)/1000)
          FROM purchase_order_lines l WHERE l.order_id=o.id),0) AS total_rial
      FROM purchase_orders o
      JOIN contracts c ON c.id=o.contract_id
      JOIN warehouses w ON w.id=o.warehouse_id
      WHERE o.company_id=?
      ORDER BY o.order_date DESC, o.id DESC LIMIT 200
    ''', [companyId]);
    final lineRows = await db.rawQuery('''
      SELECT l.*, i.name AS item_name, i.unit
      FROM purchase_order_lines l
      JOIN inventory_items i ON i.id=l.item_id
      JOIN purchase_orders o ON o.id=l.order_id
      WHERE o.company_id=? ORDER BY l.id
    ''', [companyId]);
    final linesByOrder = <int, List<PurchaseOrderLineView>>{};
    for (final row in lineRows) {
      linesByOrder.putIfAbsent(row['order_id'] as int, () => []).add(
            PurchaseOrderLineView(
              itemName: row['item_name'].toString(),
              unit: row['unit'].toString(),
              quantityMilli: row['quantity_milli'] as int,
              unitPriceRial: row['unit_price_rial'] as int,
              totalRial: lineTotalRial(
                  quantityMilli: row['quantity_milli'] as int,
                  unitPriceRial: row['unit_price_rial'] as int),
            ),
          );
    }
    return InventorySnapshot(
      items: [
        for (final row in itemRows)
          InventoryBalance(
            itemId: row['id'] as int,
            code: row['code'].toString(),
            name: row['name'].toString(),
            unit: row['unit'].toString(),
            category: ItemCategory.byCode(row['category'].toString()) ??
                ItemCategory.other,
            balanceMilli: row['balance_milli'] as int,
            minStockMilli: (row['min_stock_milli'] as int?) ?? 0,
          ),
      ],
      warehouses: warehouses,
      movements: movements,
      orders: [
        for (final row in orderRows)
          PurchaseOrderView(
            id: row['id'] as int,
            orderNo: row['order_no'].toString(),
            date: row['order_date'].toString(),
            supplierName: row['supplier_name'].toString(),
            status: PurchaseStatus.byCode(row['status'].toString()) ??
                PurchaseStatus.draft,
            totalRial: row['total_rial'] as int,
            contractTitle: row['contract_title'].toString(),
            warehouseName: row['warehouse_name'].toString(),
            expenseId: row['expense_id'] as int?,
            lines: linesByOrder[row['id'] as int] ?? const [],
          ),
      ],
    );
  }
}
