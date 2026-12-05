import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/erp_v16_store.dart';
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
    temp = await Directory.systemTemp.createTemp('soora_v16_erp_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون ERP');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'ERP-1',
        title: 'پروژه ERP',
        employer: 'کارفرما',
        contractor: 'پیمانکار',
        startDate: '2026-01-01',
        amountRial: 100000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('correspondence is numbered, routed and searchable', () async {
    final incoming = await store.registerLetter(
      companyId,
      direction: 'IN',
      letterNo: 'IN-100',
      letterDate: '2026-02-01',
      subject: 'درخواست تحویل موقت',
      contractId: contractId,
      sender: 'کارفرما',
    );
    await store.registerLetter(
      companyId,
      direction: 'OUT',
      letterNo: 'OUT-200',
      letterDate: '2026-02-02',
      subject: 'پاسخ به درخواست تحویل',
      contractId: contractId,
      receiver: 'کارفرما',
    );
    await expectLater(
      store.registerLetter(
        companyId,
        direction: 'IN',
        letterNo: 'IN-100',
        letterDate: '2026-02-03',
        subject: 'تکرار شماره',
      ),
      throwsA(isA<ArgumentError>()),
    );
    await store.routeLetter(
      companyId,
      letterId: incoming,
      action: 'ارجاع به مدیر پروژه',
      routedTo: 'مدیر پروژه',
      actor: 'دبیرخانه',
    );
    final routed = await store.db
        .query('correspondence', where: 'id=?', whereArgs: [incoming]);
    expect(routed.single['status'], 'ROUTED');
    expect(routed.single['version'], 2);
    expect(await store.letterRoutes(incoming), hasLength(1));

    final found = await store.letters(companyId, query: 'تحویل موقت');
    expect(found.length, 1);
    expect(found.single['letter_no'], 'IN-100');
    final outgoing = await store.letters(companyId, direction: 'OUT');
    expect(outgoing.length, 1);
    await store.setLetterStatus(companyId, incoming, 'ARCHIVED');
    final archived = await store.db
        .query('correspondence', where: 'id=?', whereArgs: [incoming]);
    expect(archived.single['status'], 'ARCHIVED');
  });

  test('inventory adjustments respect negative stock and value the balance',
      () async {
    final warehouseId =
        await store.addWarehouse(companyId, name: 'انبار مرکزی');
    final itemId = await store.addInventoryItem(
      companyId,
      code: 'CEM-1',
      name: 'سیمان',
      unit: 'کیسه',
      category: ItemCategory.material,
    );
    await store.adjustInventory(
      companyId,
      contractId: contractId,
      warehouseId: warehouseId,
      itemId: itemId,
      adjustmentDate: '2026-03-01',
      direction: 'IN',
      quantityMilli: 100000,
      unitCostRial: 50000,
      reason: 'شمارش اولیه انبار',
    );
    await store.adjustInventory(
      companyId,
      contractId: contractId,
      warehouseId: warehouseId,
      itemId: itemId,
      adjustmentDate: '2026-03-02',
      direction: 'OUT',
      quantityMilli: 40000,
      reason: 'اصلاح شمارش',
    );
    await expectLater(
      store.adjustInventory(
        companyId,
        contractId: contractId,
        warehouseId: warehouseId,
        itemId: itemId,
        adjustmentDate: '2026-03-03',
        direction: 'OUT',
        quantityMilli: 100000,
        reason: 'خروج بیش از موجودی',
      ),
      throwsA(isA<Exception>()),
    );
    final valuation = await store.inventoryValuation(companyId);
    expect(valuation.length, 1);
    expect(valuation.single['balance_milli'], 60000);
    expect(valuation.single['avg_cost_rial'], 50000);
    final movements = await store.db.rawQuery(
        'SELECT COUNT(*) AS c FROM stock_movements WHERE company_id=?',
        [companyId]);
    expect(movements.first['c'], 2);
  });

  test('fiscal periods reject overlap and protect closed ranges', () async {
    final first = await store.createFiscalPeriod(companyId,
        title: '۲۰۲۶', startDate: '2026-01-01', endDate: '2026-06-30');
    await expectLater(
      store.createFiscalPeriod(companyId,
          title: 'همپوشان', startDate: '2026-06-01', endDate: '2026-12-31'),
      throwsA(isA<ArgumentError>()),
    );
    final second = await store.createFiscalPeriod(companyId,
        title: '۲۰۲۶ دوم', startDate: '2026-07-01', endDate: '2026-12-31');
    await store.addCustomer(companyId, name: 'مشتری دوره');
    await store.addExpenseWithPayment(
      contractId,
      amountRial: 3000000,
      date: '2026-01-15',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'هزینه دوره اول',
        counterpartyName: 'تأمین‌کننده',
      ),
    );
    await store.accountingSnapshot(companyId);
    final closed =
        await store.closeFiscalPeriod(companyId, first, closedBy: 'مدیر مالی');
    expect(closed.periodId, first);
    expect(closed.closingEntryId, greaterThan(0));
    final opening = await store.openingBalances(second);
    expect(opening, isNotEmpty);
    final periods = await store.fiscalPeriods(companyId);
    expect(periods.firstWhere((p) => p['id'] == first)['status'], 'CLOSED');
    // Closing an already closed period is refused.
    await expectLater(
      store.closeFiscalPeriod(companyId, first, closedBy: 'مدیر مالی'),
      throwsA(isA<StateError>()),
    );
  });

  test('cancelling an approved invoice reverses its revenue entry', () async {
    final customerId = await store.addCustomer(companyId, name: 'مشتری ابطال');
    final invoiceId = await store.createSalesInvoice(
      companyId,
      SalesInvoiceDraft(
        customerId: customerId,
        invoiceNo: 'INV-CANCEL-1',
        invoiceDate: '2026-04-01',
        lines: const [
          SalesLineDraft(
              title: 'خدمات', quantityMilli: 1000, unitPriceRial: 10000000),
        ],
      ),
    );
    await store.approveSalesInvoice(companyId, invoiceId, 'مدیر');
    await store.cancelSalesInvoice(
        companyId, invoiceId, 'اشتباه در صدور فاکتور');
    final entries = await store.db.rawQuery('''
      SELECT e.* FROM journal_entries e
      WHERE e.company_id=? AND (
        e.idempotency_key=? OR e.reversal_of=(
          SELECT id FROM journal_entries WHERE idempotency_key=?))
    ''', [companyId, 'SINV-$invoiceId', 'SINV-$invoiceId']);
    expect(entries.length, 2);
    final reversal = entries.firstWhere((e) => e['source_type'] == 'REVERSAL');
    expect(reversal['reversal_of'], isNotNull);
    final report = await store.reconcileLedger(companyId);
    expect(report.balanced, isTrue);
    final invoice = await store.db
        .query('sales_invoices', where: 'id=?', whereArgs: [invoiceId]);
    expect(invoice.single['status'], 'CANCELLED');
    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.statements.revenueRial, 0);
  });
}
