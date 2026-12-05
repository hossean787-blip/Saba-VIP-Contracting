import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/attachment_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/finance/attachment_model.dart';
import 'package:saba_vip_contracting/finance/expense_catalog.dart';
import 'package:saba_vip_contracting/security/backup_codec.dart';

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
    temp = await Directory.systemTemp.createTemp('saba_ledger_');
    final target = File('${temp.path}/saba.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون یکپارچه');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'T-1',
        title: 'پروژه آزمون دفتر کل',
        employer: 'کارفرمای آزمون',
        contractor: 'پیمانکار آزمون',
        startDate: '2026-11-01',
        amountRial: 10000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('seed upgrades to v14 and automatic ledger is balanced', () async {
    final version = await store.db.rawQuery('PRAGMA user_version');
    expect(version.first['user_version'], 16);

    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 1000000,
      date: '2026-11-02',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان کارگاه',
        counterpartyName: 'فروشنده مصالح',
      ),
      paidRial: 400000,
    );
    await store.addStatement(contractId,
        number: 'S-1',
        date: '2026-11-10',
        grossRial: 5000000,
        vatRial: 500000,
        deductionsRial: 100000,
        status: 'APPROVED');

    // Creation and balanced ledger posting must commit as one transaction;
    // the ledger must already contain all three entries before any rebuild.
    final immediateEntries = await store.db.query('journal_entries',
        where: 'company_id=? AND status=?',
        whereArgs: [companyId, 'POSTED']);
    expect(immediateEntries.length, 3);
    expect(
      immediateEntries.map((row) => row['source_type']).toSet(),
      {'EXPENSE', 'PAYMENT', 'STATEMENT'},
    );

    final snapshot = await store.accountingSnapshot(companyId);
    expect(snapshot.accounts.length, greaterThanOrEqualTo(30));
    expect(snapshot.entries.length, 3);
    expect(snapshot.trialBalance.balanced, isTrue);
    expect(snapshot.statements.revenueRial, 5000000);
    expect(snapshot.statements.expenseRial, 1000000);
    expect(snapshot.statements.netProfitRial, 4000000);
    expect(snapshot.statements.balanced, isTrue);

    final attachmentBytes =
        Uint8List.fromList(List<int>.generate(256, (i) => i % 251));
    await store.addAttachment(
      companyId: companyId,
      contractId: contractId,
      entity: AttachmentEntity.expense,
      entityId: expenseId,
      fileName: 'فاکتور-سیمان.pdf',
      mimeType: 'application/pdf',
      content: attachmentBytes,
    );
    final listed = await store.attachments(
      companyId: companyId,
      contractId: contractId,
      entity: AttachmentEntity.expense,
      entityId: expenseId,
    );
    expect(listed.length, 1);
    expect(listed.single.fileName, 'فاکتور-سیمان.pdf');
    expect(
        await store.attachmentContent(
            companyId: companyId,
            contractId: contractId,
            attachmentId: listed.single.id),
        attachmentBytes);

    // The real snapshot is the payload encrypted by BackupCodec.
    final clearSqlite = await store.snapshotDatabase();
    const password = 'integration-password-123';
    const codec = BackupCodec(iterations: 300);
    final encrypted = await codec.encrypt(clearSqlite, password);
    final decrypted = await codec.decrypt(encrypted, password);
    final restoredPath = '${temp.path}/restored.sqlite';
    await File(restoredPath).writeAsBytes(decrypted, flush: true);
    final restored = await OfflineStore.openAt(restoredPath);
    try {
      final restoredRows = await restored.attachments(
        companyId: companyId,
        contractId: contractId,
        entity: AttachmentEntity.expense,
        entityId: expenseId,
      );
      expect(restoredRows.length, 1);
      expect(
          await restored.attachmentContent(
              companyId: companyId,
              contractId: contractId,
              attachmentId: restoredRows.single.id),
          attachmentBytes);
      final restoredLedger = await restored.accountingSnapshot(companyId);
      expect(restoredLedger.entries.length, 3);
      expect(restoredLedger.trialBalance.balanced, isTrue);
      expect(restoredLedger.statements.netProfitRial, 4000000);
    } finally {
      await restored.db.close();
    }
  });
}
