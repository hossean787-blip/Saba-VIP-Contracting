import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/statement_deduction_store.dart';
import 'package:saba_vip_contracting/data/erp_v16_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/finance/deduction_model.dart';
import 'package:saba_vip_contracting/finance/expense_catalog.dart';
import 'package:saba_vip_contracting/finance/finance_kind.dart';
import 'package:saba_vip_contracting/finance/receipt_catalog.dart';

const _materials = ExpenseDetail(
  categoryCode: 'materials',
  detailTitle: 'خرید مصالح',
  counterpartyName: 'تأمین‌کننده آزمون',
);

const _receipt = ReceiptDetail(
  categoryCode: 'on_account',
  detailTitle: 'علی‌الحساب',
  payerName: 'کارفرمای آزمون',
  paymentMethod: 'TRANSFER',
  referenceNo: 'TRX-1',
);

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
    temp = await Directory.systemTemp.createTemp('soora_legacy_gl_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون سند اتمیک');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'LEG-1',
        title: 'پروژه آزمون اسناد اصلی',
        employer: 'کارفرمای آزمون',
        contractor: 'پیمانکار آزمون',
        startDate: '2026-01-01',
        endDate: '2026-12-31',
        amountRial: 1000000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  Future<int> entryCount() async {
    final rows = await store.db.rawQuery(
        "SELECT COUNT(*) AS c FROM journal_entries WHERE company_id=? AND status='POSTED'",
        [companyId]);
    return rows.first['c'] as int;
  }

  test('expense, payment, receipt and statement post atomically and balance',
      () async {
    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 1000000,
      paidRial: 400000,
      date: '2026-02-01',
      expenseDetail: _materials,
    );
    final receiptId = await store.addMoney(
      contractId,
      kind: 'receipts',
      amountRial: 500000,
      date: '2026-02-02',
      receiptDetail: _receipt,
    );
    await store.addStatement(contractId,
        number: 'ST-1',
        date: '2026-02-10',
        grossRial: 2000000,
        vatRial: 200000,
        deductionsRial: 100000,
        status: 'APPROVED');

    final expenseEntry =
        await store.journalEntryForSource(companyId, 'EXPENSE', expenseId);
    expect(expenseEntry, isNotNull);
    final receiptEntry =
        await store.journalEntryForSource(companyId, 'RECEIPT', receiptId);
    expect(receiptEntry, isNotNull);

    final report = await store.reconcileLedger(companyId);
    expect(report.missing, isEmpty);
    expect(report.orphanEntries, isEmpty);
    expect(report.balanced, isTrue);
    expect(await entryCount(), 4); // expense, payment, receipt, statement
  });

  test('editing an expense reverses the old entry and posts the revision',
      () async {
    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 1000000,
      paidRial: 400000,
      date: '2026-02-01',
      expenseDetail: _materials,
    );
    expect(await entryCount(), 2);

    await store.updateExpense(
      contractId,
      expenseId,
      amountRial: 1500000,
      date: '2026-02-03',
      expenseDetail: _materials,
      reason: 'اصلاح مبلغ بر اساس فاکتور نهایی',
      actor: 'حسابدار آزمون',
      requestKey: 'REQ-EXP-1',
    );

    // Original, reversal, revised entry and the untouched payment.
    expect(await entryCount(), 4);
    final entries = await store.db.rawQuery('''
      SELECT e.id, e.source_type, e.reversal_of, e.description,
        e.idempotency_key,
        COALESCE((SELECT SUM(l.debit_rial) FROM journal_lines l
          WHERE l.entry_id=e.id),0) AS debit_total
      FROM journal_entries e
      WHERE e.company_id=? ORDER BY e.id
    ''', [companyId]);
    final expenseEntries =
        entries.where((e) => e['source_type'] == 'EXPENSE').toList();
    expect(expenseEntries.length, 2);
    expect(expenseEntries.last['debit_total'], 1500000);
    expect(
        expenseEntries.last['idempotency_key'], 'LEGACY-EXPENSE-$expenseId-R1');
    final reversals =
        entries.where((e) => e['source_type'] == 'REVERSAL').toList();
    expect(reversals.length, 1);
    expect(reversals.single['reversal_of'], expenseEntries.first['id']);

    final audit = await store.db.query('audit_log',
        where: "company_id=? AND action='FINANCIAL_UPDATE'",
        whereArgs: [companyId]);
    expect(audit.length, 1);
    final detail =
        jsonDecode(audit.single['detail'] as String) as Map<String, dynamic>;
    expect(detail['reason'], 'اصلاح مبلغ بر اساس فاکتور نهایی');
    expect(detail['actor'], 'حسابدار آزمون');
    expect(detail['requestKey'], 'REQ-EXP-1');
    expect((detail['before'] as Map)['amount_rial'], 1000000);
    expect((detail['after'] as Map)['amount_rial'], 1500000);

    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.expenseRial, 1500000);

    // A repeated request key is a no-op, not a second reversal.
    await store.updateExpense(
      contractId,
      expenseId,
      amountRial: 1500000,
      date: '2026-02-03',
      expenseDetail: _materials,
      reason: 'اصلاح مبلغ بر اساس فاکتور نهایی',
      actor: 'حسابدار آزمون',
      requestKey: 'REQ-EXP-1',
    );
    expect(await entryCount(), 4);
  });

  test('deleting an expense keeps history and reverses its payment', () async {
    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 700000,
      paidRial: 700000,
      date: '2026-02-01',
      expenseDetail: _materials,
    );
    expect(await entryCount(), 2);

    await store.deleteFinancialRecord(
        contractId, expenseId, FinanceKind.expenses,
        reason: 'سند اشتباه ثبت شده بود', actor: 'مدیر مالی');

    expect(
        (await store.db
                .query('expenses', where: 'id=?', whereArgs: [expenseId]))
            .isEmpty,
        isTrue);
    expect(
        (await store.db.query('payments',
                where: 'contract_id=?', whereArgs: [contractId]))
            .isEmpty,
        isTrue);
    // Nothing was erased from the ledger; it was reversed.
    expect(await entryCount(), 4);
    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.expenseRial, 0);
    final report = await store.reconcileLedger(companyId);
    expect(report.orphanEntries, isEmpty);
  });

  test('editing a receipt and approving a draft statement posts revisions',
      () async {
    final receiptId = await store.addMoney(
      contractId,
      kind: 'receipts',
      amountRial: 500000,
      date: '2026-02-02',
      receiptDetail: _receipt,
    );
    await store.updateReceipt(
      contractId,
      receiptId,
      amountRial: 600000,
      date: '2026-02-04',
      receiptDetail: _receipt,
      reason: 'اصلاح مبلغ رسید بانکی',
    );
    final statementId = await store.addStatement(contractId,
        number: 'ST-D', date: '2026-02-10', grossRial: 3000000);
    expect(
        await store.journalEntryForSource(companyId, 'STATEMENT', statementId),
        isNull);
    await store.updateStatement(
      contractId,
      statementId,
      number: 'ST-D',
      date: '2026-02-11',
      grossRial: 3000000,
      vatRial: 300000,
      deductionsRial: 0,
      status: 'APPROVED',
      reason: 'تأیید صورت‌وضعیت توسط کارفرما',
    );
    final statementEntry =
        await store.journalEntryForSource(companyId, 'STATEMENT', statementId);
    expect(statementEntry, isNotNull);

    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.revenueRial, 3000000);
    final report = await store.reconcileLedger(companyId);
    expect(report.missing, isEmpty);
    expect(report.orphanEntries, isEmpty);
  });

  test('a closed fiscal period blocks editing and changes nothing', () async {
    final periodId = await store.createFiscalPeriod(
      companyId,
      title: 'ژانویه ۲۰۲۶',
      startDate: '2026-01-01',
      endDate: '2026-01-31',
    );
    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 900000,
      date: '2026-01-15',
      expenseDetail: _materials,
    );
    await store.closeFiscalPeriod(companyId, periodId, closedBy: 'مدیر مالی');
    final before = await entryCount();

    await expectLater(
      store.updateExpense(
        contractId,
        expenseId,
        amountRial: 950000,
        date: '2026-01-16',
        expenseDetail: _materials,
        reason: 'اصلاح پس از بستن دوره',
      ),
      throwsA(isA<StateError>()),
    );
    final row = (await store.db
            .query('expenses', where: 'id=?', whereArgs: [expenseId]))
        .single;
    expect(row['amount_rial'], 900000);
    expect(await entryCount(), before);

    await expectLater(
      store.deleteFinancialRecord(contractId, expenseId, FinanceKind.expenses,
          reason: 'حذف پس از بستن دوره'),
      throwsA(isA<StateError>()),
    );
    expect(
        (await store.db
                .query('expenses', where: 'id=?', whereArgs: [expenseId]))
            .length,
        1);
  });

  test('a legacy statement written outside the store still posts on change',
      () async {
    // Mirrors the Android integration test: a statement/receipt inserted with
    // raw SQL, then amended through the deduction workflow.
    final statementId = await store.db.insert('statements', {
      'contract_id': contractId,
      'statement_no': 'INT-001',
      'statement_date': '2026-11-10',
      'gross_rial': 1000000,
      'vat_rial': 0,
      'deductions_rial': 0,
      'status': 'APPROVED',
    });
    final receiptId = await store.db.insert('receipts', {
      'contract_id': contractId,
      'receipt_date': '2026-11-11',
      'amount_rial': 500000,
      'category_code': 'statement_collection',
      'detail_title': 'وصول کار تأییدشده',
      'counterparty_name': 'کارفرمای آزمون',
      'reference_no': 'BANK-001',
      'payment_method': 'TRANSFER',
    });
    await store.db.insert('statement_receipt_allocations', {
      'statement_id': statementId,
      'receipt_id': receiptId,
      'amount_rial': 400000,
    });
    await store.replaceStatementDeductions(
      companyId: companyId,
      contractId: contractId,
      statementId: statementId,
      lines: const [
        DeductionLine(
            kind: 'retention', amountRial: 100000, basisRef: 'بند ۱۰ پیمان'),
        DeductionLine(
            kind: 'insurance', amountRial: 200000, basisRef: 'نامه بیمه ۲۱'),
      ],
      reason: 'تفکیک مبالغ با مدارک پیمان',
    );
    final entry = await store.journalEntryForSource(
        companyId, 'STATEMENT', statementId);
    expect(entry, isNotNull);
    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.revenueRial, 1000000);
    expect(await store.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('repairing missing postings never duplicates existing entries',
      () async {
    await store.addExpenseWithPayment(
      contractId,
      amountRial: 250000,
      date: '2026-02-01',
      expenseDetail: _materials,
    );
    final before = await entryCount();
    await store.rebuildOperationalPostings(companyId);
    await store.rebuildOperationalPostings(companyId);
    await store.rebuildLedger(companyId);
    expect(await entryCount(), before);
    final report = await store.reconcileLedger(companyId);
    expect(report.missing, isEmpty);
    expect(report.balanced, isTrue);
  });
}
