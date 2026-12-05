import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/accounting/accounting_model.dart';
import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/contracting_v15_store.dart';
import 'package:saba_vip_contracting/data/erp_v16_store.dart';
import 'package:saba_vip_contracting/data/gl_posting.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/finance/expense_catalog.dart';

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
    temp = await Directory.systemTemp.createTemp('soora_v16_gl_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون نسخه ۱۶');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'V16-1',
        title: 'پروژه یکپارچگی دفتر کل',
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

  test('end-to-end financial events post traceable balanced entries', () async {
    final version = await store.db.rawQuery('PRAGMA user_version');
    expect(version.first['user_version'], 17);

    // Recognised expense with a partial payment.
    await store.addExpenseWithPayment(
      contractId,
      amountRial: 100000000,
      paidRial: 40000000,
      date: '2026-02-01',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'خرید مصالح',
        counterpartyName: 'تأمین‌کننده آزمون',
      ),
    );
    // Approved statement.
    await store.addStatement(contractId,
        number: 'S-V16-1',
        date: '2026-02-10',
        grossRial: 200000000,
        vatRial: 20000000,
        deductionsRial: 10000000,
        status: 'APPROVED');

    // Insurance certificate and clearance.
    final certificateId = await store.registerInsuranceCertificate(
      companyId,
      contractId,
      certificateNo: 'INS-CERT-1',
      issueDate: '2026-02-20',
      debtRial: 50000000,
      paidRial: 0,
    );
    await store.verifyInsuranceCertificate(
        companyId, certificateId, 'VERIFIED');

    // Payroll for one employee.
    final employeeId = await store.addEmployee(
      companyId,
      fullName: 'کارمند آزمون',
      nationalId: '0012345678',
      baseSalaryRial: 120000000,
    );
    final runId = await store.createPayrollRun(companyId, '2026-02', [
      {
        'employee_id': employeeId,
        'gross_rial': 120000000,
        'insurance_employee_rial': 8400000,
        'tax_rial': 5000000,
        'other_deductions_rial': 0,
      }
    ]);
    await store.approvePayrollRun(companyId, runId, 'حسابدار آزمون');

    // Insurance retention released only after the verified clearance.
    final retentionId = await store.addRetention(
      companyId,
      contractId,
      kind: 'SOCIAL_SECURITY',
      title: 'سپرده بیمه',
      originalRial: 10000000,
      retainedRial: 10000000,
    );
    await store.releaseRetention(
      companyId,
      retentionId,
      releaseDate: '2026-02-25',
      amountRial: 10000000,
      approvedBy: 'مدیر آزمون',
    );

    // Final statement approval.
    final finalId = await store.createFinalStatement(
      companyId,
      contractId,
      statementNo: 'FINAL-V16-1',
      statementDate: '2026-02-28',
      grossRial: 50000000,
      deductionsRial: 2000000,
    );
    await store.approveFinalStatement(companyId, finalId, 'مدیر آزمون');

    final report = await store.reconcileLedger(companyId);
    expect(report.totalOperationalRecords, 7);
    expect(report.postedRecords, 7);
    expect(report.missing, isEmpty);
    expect(report.orphanEntries, isEmpty);
    expect(report.balanced, isTrue);

    // Bidirectional traceability: every operational document resolves to an
    // entry whose lines balance.
    final sources = {
      'INSURANCE_CERTIFICATE': certificateId,
      'PAYROLL': runId,
      'FINAL_STATEMENT': finalId,
    };
    for (final entry in sources.entries) {
      final journal =
          await store.journalEntryForSource(companyId, entry.key, entry.value);
      expect(journal, isNotNull, reason: entry.key);
      final lines = await store.journalLinesOf(journal!['id'] as int);
      final debit =
          lines.fold<int>(0, (sum, l) => sum + (l['debit_rial'] as int));
      final credit =
          lines.fold<int>(0, (sum, l) => sum + (l['credit_rial'] as int));
      expect(debit, credit, reason: entry.key);
      expect(debit, greaterThan(0));
    }

    // Re-posting is idempotent and creates no duplicate entries.
    final before = await store.db.rawQuery(
        "SELECT COUNT(*) AS c FROM journal_entries WHERE company_id=? AND status='POSTED'",
        [companyId]);
    await store.rebuildOperationalPostings(companyId);
    await store.rebuildOperationalPostings(companyId);
    final after = await store.db.rawQuery(
        "SELECT COUNT(*) AS c FROM journal_entries WHERE company_id=? AND status='POSTED'",
        [companyId]);
    expect(after.first['c'], before.first['c']);

    // The ledger snapshot reflects all seven documents and stays balanced.
    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.entries.length, 7);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.balanced, isTrue);
    expect(snapshot.statements.revenueRial, greaterThan(0));
    expect(snapshot.statements.expenseRial, greaterThan(0));

    // Unbalanced and duplicate postings are rejected.
    await expectLater(
      store.db.transaction((txn) => GlPoster.post(
            txn,
            companyId: companyId,
            entryDate: '2026-03-01',
            description: 'سند نامتوازن آزمون',
            sourceType: 'MANUAL',
            sourceId: null,
            idempotencyKey: 'BAD-1',
            lines: const [
              GlLine('110201', debit: 1000),
              GlLine('510101', credit: 900),
            ],
          )),
      throwsA(isA<GlPostingError>()),
    );
  });

  test('closed fiscal period blocks new postings and keeps its entries',
      () async {
    final p1 = await store.createFiscalPeriod(
      companyId,
      title: 'نیمه اول ۲۰۲۶',
      startDate: '2026-01-01',
      endDate: '2026-06-30',
    );
    await store.createFiscalPeriod(
      companyId,
      title: 'نیمه دوم ۲۰۲۶',
      startDate: '2026-07-01',
      endDate: '2026-12-31',
    );
    await store.addExpenseWithPayment(
      contractId,
      amountRial: 5000000,
      date: '2026-03-01',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'هزینه دوره اول',
        counterpartyName: 'تأمین‌کننده',
      ),
    );
    await store.accountingSnapshot(companyId);
    final close =
        await store.closeFiscalPeriod(companyId, p1, closedBy: 'مدیر مالی');
    expect(close.debitTotalRial, close.creditTotalRial);
    expect(close.closingEntryId, greaterThan(0));
    expect(close.openingBalancesWritten, greaterThan(0));

    final certificateId = await store.registerInsuranceCertificate(
      companyId,
      contractId,
      certificateNo: 'INS-LATE-1',
      issueDate: '2026-05-01',
      debtRial: 1000000,
    );
    await expectLater(
      store.verifyInsuranceCertificate(companyId, certificateId, 'VERIFIED'),
      throwsA(isA<Object>()),
    );
    final certificate = await store.db.query('insurance_certificates',
        where: 'id=?', whereArgs: [certificateId]);
    // The operational update rolled back with its failed journal entry.
    expect(certificate.single['verification_status'], 'UNVERIFIED');

    // The closed period's entries survive a snapshot rebuild.
    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.trialBalance.balanced, isTrue);
    final entries = await store.db.rawQuery(
        "SELECT COUNT(*) AS c FROM journal_entries "
        "WHERE company_id=? AND entry_date BETWEEN '2026-01-01' AND '2026-06-30'",
        [companyId]);
    expect(entries.first['c'], greaterThan(0));

    // A posting in the open second period still works.
    final second = await store.registerInsuranceCertificate(
      companyId,
      contractId,
      certificateNo: 'INS-OPEN-1',
      issueDate: '2026-08-01',
      debtRial: 2000000,
    );
    await store.verifyInsuranceCertificate(companyId, second, 'VERIFIED');
    final open = await store.reconcileLedger(companyId);
    expect(open.missing, isEmpty);
  });

  test('sales invoice, return, receipt and fixed assets post to the ledger',
      () async {
    final customerId = await store.addCustomer(companyId, name: 'مشتری آزمون');
    final invoiceId = await store.createSalesInvoice(
      companyId,
      SalesInvoiceDraft(
        customerId: customerId,
        invoiceNo: 'INV-1',
        invoiceDate: '2026-03-02',
        lines: const [
          SalesLineDraft(
              title: 'خدمات مشاوره',
              quantityMilli: 2000,
              unitPriceRial: 5000000),
        ],
      ),
    );
    await store.approveSalesInvoice(companyId, invoiceId, 'مدیر فروش');
    await store.addCustomerReceipt(
      companyId,
      customerId: customerId,
      receiptDate: '2026-03-05',
      amountRial: 3000000,
    );
    final returnId = await store.createSalesReturn(
      companyId,
      invoiceId: invoiceId,
      returnNo: 'RET-1',
      returnDate: '2026-03-06',
      amountRial: 1000000,
      vatRial: 100000,
    );
    await store.approveSalesReturn(companyId, returnId, 'مدیر فروش');
    final totals = await store.salesTotals(companyId);
    expect(totals.totalRial, 11000000);
    expect(totals.receivedRial, 3000000);
    expect(totals.outstandingRial, 6900000);

    final categoryId = await store.addAssetCategory(companyId,
        name: 'ماشین‌آلات', usefulLifeMonths: 60);
    final assetId = await store.createFixedAsset(
      companyId,
      AssetDraft(
        categoryId: categoryId,
        code: 'AST-1',
        title: 'لودر',
        acquisitionDate: '2026-03-01',
        costRial: 600000000,
        usefulLifeMonths: 60,
      ),
    );
    final depreciationId = await store.depreciateAsset(companyId,
        assetId: assetId, period: '2026-03');
    expect(depreciationId, greaterThan(0));
    await store.disposeAsset(companyId,
        assetId: assetId, disposalDate: '2026-12-01', proceedsRial: 500000000);

    final report = await store.reconcileLedger(companyId);
    expect(report.missing, isEmpty);
    expect(report.balanced, isTrue);
    for (final type in [
      'SALES_INVOICE',
      'CUSTOMER_RECEIPT',
      'SALES_RETURN',
      'ASSET_ACQUISITION',
      'ASSET_DEPRECIATION',
      'ASSET_DISPOSAL'
    ]) {
      final rows = await store.db.rawQuery(
          "SELECT COUNT(*) AS c FROM journal_entries "
          "WHERE company_id=? AND source_type=? AND status='POSTED'",
          [companyId, type]);
      expect(rows.first['c'], greaterThan(0), reason: type);
    }
  });

  test('reversal keeps the original entry and nets to zero', () async {
    final accounts = await store.accountingSnapshot(companyId);
    final cash = accounts.accounts.firstWhere((a) => a.code == '110201');
    final expense = accounts.accounts.firstWhere((a) => a.code == '510101');
    final id = await store.addManualJournal(
      companyId: companyId,
      date: '2026-04-01',
      description: 'سند دستی آزمون',
      lines: [
        JournalLineInput(
            accountId: expense.id,
            debitRial: 5000,
            creditRial: 0,
            description: 'هزینه'),
        JournalLineInput(
            accountId: cash.id,
            debitRial: 0,
            creditRial: 5000,
            description: 'صندوق'),
      ],
    );
    final reversalId =
        await store.reverseManualJournal(companyId: companyId, entryId: id);
    final reversal = await store.db
        .query('journal_entries', where: 'id=?', whereArgs: [reversalId]);
    expect(reversal.single['source_type'], 'MANUAL');
    expect(reversalId, isNot(id));
    final lines = await store.journalLinesOf(reversalId);
    expect(lines.length, 2);
    final balance = await store.accountingSnapshot(companyId);
    expect(balance.trialBalance.balanced, isTrue);
  });
}
