import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/inventory_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/finance/expense_catalog.dart';
import 'package:saba_vip_contracting/inventory/inventory_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late OfflineStore store;
  late int companyId;
  late int contractId;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('soora_inventory_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون انبار');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'W-1',
        title: 'پروژه آزمون انبار',
        employer: 'کارفرمای آزمون',
        contractor: 'پیمانکار آزمون',
        startDate: '2026-11-01',
        amountRial: 50000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  Future<int> accountId(String code) async => (await store.db.query(
        'accounting_accounts',
        columns: ['id'],
        where: 'company_id=? AND code=?',
        whereArgs: [companyId, code],
      ))
          .single['id'] as int;

  Future<List<Map<String, Object?>>> linesOf(int entryId) =>
      store.db.rawQuery('''
        SELECT a.code, l.debit_rial, l.credit_rial
        FROM journal_lines l JOIN accounting_accounts a ON a.id=l.account_id
        WHERE l.entry_id=? ORDER BY l.id
      ''', [entryId]);

  test('independent payment posts to advance, not negative payable', () async {
    await store.addExpenseWithPayment(
      contractId,
      amountRial: 1000000,
      date: '2026-11-02',
      expenseDetail: const ExpenseDetail(
          categoryCode: 'materials',
          detailTitle: 'سیمان',
          counterpartyName: 'فروشنده'),
      paidRial: 400000,
      paymentMethod: 'CASH',
    );
    // A real standalone payment that is not allocated to any expense.
    final standalonePaymentId = await store.db.insert('payments', {
      'contract_id': contractId,
      'payment_date': '2026-11-03',
      'amount_rial': 250000,
      'payment_method': 'CHECK',
      'memo': 'علی‌الحساب مستقل',
    });

    final snapshot = await store.accountingSnapshot(companyId);
    // One expense entry, one allocated payment entry and one standalone one.
    expect(snapshot.entries.length, 3);
    expect(snapshot.trialBalance.balanced, isTrue);
    final paymentEntry = snapshot.entries.firstWhere((entry) =>
        entry.sourceType == 'PAYMENT' && entry.sourceId == standalonePaymentId);
    final paymentLines = await linesOf(paymentEntry.id);
    final byCode = {
      for (final line in paymentLines)
        line['code'].toString(): (
          debit: line['debit_rial'] as int,
          credit: line['credit_rial'] as int
        ),
    };
    expect(byCode['115001']!.debit, 250000);
    expect(byCode['210101'], isNull, reason: 'مستقل نباید بدهی بسازد');
    expect(byCode['110301']!.credit, 250000);

    final expenseEntry =
        snapshot.entries.firstWhere((entry) => entry.sourceType == 'EXPENSE');
    final expenseLines = await linesOf(expenseEntry.id);

    final paymentOfExpense =
        snapshot.entries.where((entry) => entry.sourceType == 'PAYMENT').length;
    expect(paymentOfExpense, 2);
    final cashEntry = snapshot.entries.firstWhere((entry) =>
        entry.sourceType == 'PAYMENT' && entry.id != paymentEntry.id);
    final cashLines = await linesOf(cashEntry.id);
    expect(
        cashLines.where(
            (line) => line['code'] == '210101' && line['debit_rial'] == 400000),
        hasLength(1));
    expect(
        cashLines.where((line) =>
            line['code'] == '110101' && line['credit_rial'] == 400000),
        hasLength(1));
    expect(expenseLines.first['debit_rial'], 1000000);
  });

  test('purchase order flow updates stock, expense and cash atomically',
      () async {
    final warehouseId =
        await store.addWarehouse(companyId, name: 'انبار مرکزی');
    final cement = await store.addInventoryItem(companyId,
        code: 'CEM-1',
        name: 'سیمان تیپ ۲',
        unit: 'کیسه',
        category: ItemCategory.material,
        minStockMilli: 5000);
    final rod = await store.addInventoryItem(companyId,
        code: 'ROD-1',
        name: 'میلگرد ۱۶',
        unit: 'کیلو',
        category: ItemCategory.material);

    final orderId = await store.createPurchaseOrder(companyId, contractId,
        orderNo: 'PO-100',
        date: '2026-11-05',
        warehouseId: warehouseId,
        supplierName: 'تأمین‌کننده مصالح',
        categoryCode: 'materials',
        lines: [
          PurchaseLineDraft(
              itemId: cement, quantityMilli: 20000, unitPriceRial: 150000),
          PurchaseLineDraft(
              itemId: rod, quantityMilli: 500000, unitPriceRial: 40000),
        ]);
    // Receiving a draft order is rejected.
    await expectLater(
        store.receivePurchaseOrder(companyId, orderId, date: '2026-11-06'),
        throwsA(isA<StateError>()));
    await store.approvePurchaseOrder(companyId, orderId);

    final expenseId = await store.receivePurchaseOrder(companyId, orderId,
        date: '2026-11-06', paidRial: 2000000, paymentMethod: 'CASH');

    final rows =
        await store.db.query('expenses', where: 'id=?', whereArgs: [expenseId]);
    expect(rows.single['amount_rial'], 23000000);
    expect(rows.single['category_code'], 'materials');

    var snapshot = await store.inventorySnapshot(companyId);
    expect(
        snapshot.items.firstWhere((item) => item.itemId == cement).balanceMilli,
        20000);
    expect(snapshot.items.firstWhere((item) => item.itemId == rod).balanceMilli,
        500000);
    expect(snapshot.movements.length, 2);
    expect(snapshot.orders.single.status, PurchaseStatus.received);
    expect(snapshot.orders.single.totalRial, 23000000);

    // A second receipt must never duplicate stock or cost.
    await expectLater(
        store.receivePurchaseOrder(companyId, orderId, date: '2026-11-07'),
        throwsA(isA<StateError>()));

    final ledger = await store.accountingSnapshot(companyId);
    expect(ledger.trialBalance.balanced, isTrue);
    expect(ledger.statements.expenseRial, 23000000);
    final paymentEntry =
        ledger.entries.firstWhere((entry) => entry.sourceType == 'PAYMENT');
    final paymentLines = await linesOf(paymentEntry.id);
    expect(paymentLines.any((line) => line['code'] == '210101'), isTrue);
    expect(paymentLines.any((line) => line['credit_rial'] == 2000000), isTrue);

    // Stock issue reduces inventory without recognizing a second expense.
    await store.addStockMovement(companyId, contractId,
        warehouseId: warehouseId,
        itemId: cement,
        direction: StockDirection.outbound,
        quantityMilli: 5000,
        date: '2026-11-08');
    snapshot = await store.inventorySnapshot(companyId);
    expect(
        snapshot.items.firstWhere((item) => item.itemId == cement).balanceMilli,
        15000);
    final afterIssue = await store.accountingSnapshot(companyId);
    expect(afterIssue.statements.expenseRial, 23000000);
    expect(afterIssue.entries.length, 2);

    await expectLater(
        store.addStockMovement(companyId, contractId,
            warehouseId: warehouseId,
            itemId: cement,
            direction: StockDirection.outbound,
            quantityMilli: 20000,
            date: '2026-11-09'),
        throwsArgumentError);

    // Ledger accounts for a cash purchase must be cash, not bank.
    final cashLines = await linesOf(paymentEntry.id);
    expect(
        cashLines.any((line) =>
            line['code'] == '110101' && line['credit_rial'] == 2000000),
        isTrue);
    expect(await accountId('115001'), isPositive);
  });

  test('purchase request converts to a priced purchase order', () async {
    final warehouseId =
        await store.addWarehouse(companyId, name: 'انبار درخواست');
    final itemId = await store.addInventoryItem(
      companyId,
      code: 'REQ-1',
      name: 'کالای درخواست',
      unit: 'عدد',
      category: ItemCategory.material,
    );
    final requestId = await store.createPurchaseRequest(
      companyId,
      contractId,
      warehouseId: warehouseId,
      requestNo: 'PR-1',
      date: '2026-11-10',
      lines: [
        PurchaseLineDraft(
          itemId: itemId,
          quantityMilli: 3000,
          unitPriceRial: 1000,
        )
      ],
    );
    await store.approvePurchaseRequest(companyId, requestId);
    await expectLater(
      store.convertPurchaseRequest(
        companyId,
        requestId,
        orderNo: 'PO-REQ-1',
        supplierName: 'تأمین‌کننده آزمون',
        categoryCode: 'materials',
        date: '2026-11-11',
        unitPricesRial: const {}, // missing price must fail closed
      ),
      throwsArgumentError,
    );
    final orderId = await store.convertPurchaseRequest(
      companyId,
      requestId,
      orderNo: 'PO-REQ-1',
      supplierName: 'تأمین‌کننده آزمون',
      categoryCode: 'materials',
      date: '2026-11-11',
      unitPricesRial: {itemId: 1200},
    );
    final snapshot = await store.inventorySnapshot(companyId);
    expect(snapshot.orders.map((order) => order.id), contains(orderId));
    expect(snapshot.orders.single.totalRial, 3600);
  });
}
