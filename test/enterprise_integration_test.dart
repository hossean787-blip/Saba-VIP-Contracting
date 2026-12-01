import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:saba_vip_contracting/data/accounting_store.dart';
import 'package:saba_vip_contracting/data/enterprise_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/enterprise/enterprise_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late OfflineStore store;
  late int companyId;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('soora_enterprise_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون سازمانی');
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  Future<int> contract(String number) => store.saveContract(
        companyId,
        ContractDraft(
          number: number,
          title: 'پروژه $number',
          employer: 'کارفرمای آزمون',
          contractor: 'شرکت آزمون سازمانی',
          startDate: '2026-11-01',
          amountRial: 50000000,
        ),
      );

  test('v13 migration preserves data and all enterprise tables exist',
      () async {
    final version = await store.db.rawQuery('PRAGMA user_version');
    expect(version.first['user_version'], 14);
    final tables = (await store.db.rawQuery(
            "SELECT name FROM sqlite_master WHERE type='table'"))
        .map((row) => row['name'])
        .toSet();
    expect(
        tables.containsAll({
          'tender_opportunities',
          'crm_clients',
          'risk_register',
          'legal_cases',
          'fleet_assets',
          'fx_rates',
          'approval_requests'
        }),
        isTrue);
  });

  test('scenario 1: tender is won and converted into a real contract',
      () async {
    final tenderId = await store.addTender(companyId,
        tenderNo: 'TN-1',
        title: 'مناقصه راه',
        clientName: 'شهرداری آزمون',
        deadline: '2026-12-10',
        estimatedCostRial: 100000000,
        bidPriceRial: 112000000,
        guaranteeRial: 5000000,
        guaranteeExpiry: '2026-12-20',
        riskScore: 35);
    await store.submitTender(companyId, tenderId);
    final contractId = await store.winTender(companyId, tenderId,
        contractNo: 'C-TN-1', startDate: '2026-12-15');
    final row = (await store.db.query('contracts',
            where: 'id=?', whereArgs: [contractId]))
        .single;
    expect(row['amount_rial'], 112000000);
    expect(row['title'], 'مناقصه راه');
    final tender = (await store.tenders(companyId)).single;
    expect(tender['status'], 'WON');
    expect(tender['contract_id'], contractId);
    await expectLater(
        store.winTender(companyId, tenderId,
            contractNo: 'C-TN-2', startDate: '2026-12-15'),
        throwsA(isA<StateError>()));
  });

  test('scenario 3: CRM client and opportunity convert to contract', () async {
    final clientId = await store.addClient(companyId,
        name: 'کارفرمای CRM', phone: '02100000000', creditRating: 4);
    await store.addInteraction(companyId, clientId,
        date: '2026-11-20',
        channel: 'MEETING',
        summary: 'جلسه معرفی و بررسی شرایط',
        followUpOn: '2026-12-01');
    final interaction = (await store.crmInteractions(companyId)).single;
    await store.completeFollowUp(companyId, interaction['id'] as int);
    final opportunityId = await store.addOpportunity(
        companyId, clientId,
        title: 'احداث ساختمان اداری',
        estimatedValueRial: 80000000,
        stage: 'PROPOSAL');
    final contractId = await store.convertOpportunity(
        companyId, opportunityId,
        contractNo: 'C-CRM-1', startDate: '2026-12-05');
    final contract = (await store.db.query('contracts',
            where: 'id=?', whereArgs: [contractId]))
        .single;
    expect(contract['amount_rial'], 80000000);
    final opportunity = (await store.crmOpportunities(companyId)).single;
    expect(opportunity['stage'], 'WON');
    expect(opportunity['contract_id'], contractId);
    await expectLater(
        store.convertOpportunity(companyId, opportunityId,
            contractNo: 'C-CRM-2', startDate: '2026-12-05'),
        throwsA(isA<StateError>()));
  });

  test('scenario 4: legal case is linked to contract and documents', () async {
    final contractId = await contract('C-LEGAL');
    final caseId = await store.addLegalCase(companyId, contractId,
        title: 'ادعای تأخیر کارفرما',
        kind: 'CLAIM',
        counterparty: 'کارفرمای آزمون',
        amountClaimedRial: 12000000,
        expectedRecoveryRial: 8000000,
        openedOn: '2026-11-10',
        deadlineOn: '2027-01-10',
        description: 'صورت‌جلسه و مکاتبات پیوست است.');
    final bytes = Uint8List.fromList(List<int>.generate(300, (i) => i % 251));
    await store.addEnterpriseDocument(companyId,
        contractId: contractId,
        entityType: 'legal',
        entityId: caseId,
        fileName: 'اظهارنامه.pdf',
        mimeType: 'application/pdf',
        content: bytes);
    final documents = await store.enterpriseDocuments(companyId,
        entityType: 'legal', entityId: caseId);
    expect(documents.single.fileName, 'اظهارنامه.pdf');
    expect(documents.single.sha256.length, 64);
    expect(
        await store.enterpriseDocumentContent(companyId, documents.single.id),
        bytes);
    await store.updateLegalStatus(companyId, caseId, 'SETTLED');
    final legal = (await store.legalCases(companyId)).single;
    expect(legal['status'], 'SETTLED');
    expect(legal['amount_claimed_rial'], 12000000);
  });

  test('scenario 5: risk register and corrective status with real effect',
      () async {
    final contractId = await contract('C-RISK');
    final riskId = await store.addRisk(companyId, contractId,
        title: 'تأخیر تأمین سیمان',
        category: 'TIME',
        probability: 4,
        impact: 5,
        owner: 'مدیر پروژه',
        mitigation: 'خرید از دو تأمین‌کننده و ذخیره امن');
    var risk = (await store.risks(companyId)).single;
    expect(risk['score'], 20);
    expect(riskLevelTitle(risk['score'] as int), 'بحرانی');
    await store.updateRisk(companyId, riskId,
        status: 'OCCURRED', actualCostRial: 3000000, actualDelayDays: 12);
    risk = (await store.risks(companyId)).single;
    expect(risk['status'], 'OCCURRED');
    expect(risk['actual_cost_rial'], 3000000);
    expect(risk['actual_delay_days'], 12);
    await expectLater(
        store.addRisk(companyId, contractId,
            title: 'ریسک نامعتبر',
            category: 'TIME',
            probability: 9,
            impact: 2),
        throwsArgumentError);
  });

  test('scenario 6: fleet usage recognises project expense and blocks edits',
      () async {
    final contractId = await contract('C-FLEET');
    final assetId = await store.addFleetAsset(companyId,
        code: 'EX-1',
        name: 'بیل مکانیکی',
        kind: 'MACHINE',
        ownership: 'RENTED',
        hourlyCostRial: 500000);
    final usageId = await store.recordFleetUsage(
        companyId, assetId, contractId,
        date: '2026-11-25',
        hoursMilli: 7500,
        fuelCostRial: 200000,
        operator: 'اپراتور آزمون');
    final usage = (await store.fleetUsages(companyId)).single;
    expect(usage['id'], usageId);
    expect(usage['recognized_cost_rial'], 3950000);
    final expense = (await store.db.query('expenses',
            where: 'id=?', whereArgs: [usage['expense_id']]))
        .single;
    expect(expense['amount_rial'], 3950000);
    expect(expense['category_code'], 'equipment_rental');
    final ledger = await store.accountingSnapshot(companyId);
    expect(ledger.statements.expenseRial, 3950000);
    expect(ledger.trialBalance.balanced, isTrue);
    await expectLater(
        store.db.update('fleet_usages', {'hours_milli': 1000},
            where: 'id=?', whereArgs: [usageId]),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        store.recordFleetUsage(companyId, assetId, contractId,
            date: '2026-11-26', hoursMilli: 0),
        throwsA(isA<ArgumentError>()));
  });

  test('scenario 8: multi-step approval locks the statement', () async {
    final contractId = await contract('C-APPROVAL');
    final statementId = await store.addStatement(contractId,
        number: 'S-1',
        date: '2026-11-20',
        grossRial: 10000000,
        vatRial: 1000000,
        deductionsRial: 500000,
        status: 'SUBMITTED');
    final requestId = await store.createApprovalRequest(companyId,
        contractId: contractId,
        entityType: 'statement',
        entityId: statementId,
        title: 'تأیید صورت‌وضعیت S-1',
        steps: const [
          ApprovalStepDraft(approverName: 'مدیر فنی'),
          ApprovalStepDraft(approverName: 'مدیر مالی'),
        ]);
    // Out-of-order decision is rejected by SQLite.
    await expectLater(
        store.decideApprovalStep(companyId, requestId, 2,
            approve: true, approverName: 'مدیر مالی'),
        throwsA(anything));
    await store.decideApprovalStep(companyId, requestId, 1,
        approve: true, approverName: 'مدیر فنی');
    var request = (await store.approvalRequests(companyId)).single;
    expect(request['status'], 'PENDING');
    await store.decideApprovalStep(companyId, requestId, 2,
        approve: true, approverName: 'مدیر مالی');
    request = (await store.approvalRequests(companyId)).single;
    expect(request['status'], 'APPROVED');
    final statement = (await store.db.query('statements',
            where: 'id=?', whereArgs: [statementId]))
        .single;
    expect(statement['status'], 'APPROVED');
    await expectLater(
        store.db.update('statements', {'gross_rial': 99999999},
            where: 'id=?', whereArgs: [statementId]),
        throwsA(isA<DatabaseException>()));
    await expectLater(
        store.decideApprovalStep(companyId, requestId, 1,
            approve: true, approverName: 'مدیر فنی'),
        throwsA(isA<StateError>()));
  });

  test('scenario 9: foreign currency contract and revaluation are controlled',
      () async {
    final contractId = await contract('C-FX');
    await store.addFxRate(companyId,
        currencyCode: 'USD',
        date: '2026-11-01',
        rateRial: 500000,
        source: 'بانک مرکزی');
    await store.setContractCurrency(companyId, contractId,
        currencyCode: 'USD',
        foreignAmountMinor: 12500000,
        bookingRateRial: 500000,
        bookingDate: '2026-11-01');
    final rows = await store.fxContracts(companyId);
    final row = rows.single;
    final booking = fxValueRial(
        foreignMinor: row['foreign_amount_minor'] as int,
        rateRial: row['booking_rate_rial'] as int,
        decimals: row['decimals'] as int);
    expect(booking, 62500000000);
    await store.addFxRate(companyId,
        currencyCode: 'USD', date: '2026-11-20', rateRial: 600000);
    final updated = (await store.fxContracts(companyId)).single;
    final current = fxValueRial(
        foreignMinor: updated['foreign_amount_minor'] as int,
        rateRial: updated['current_rate_rial'] as int,
        decimals: updated['decimals'] as int);
    expect(current, 75000000000);
    expect(current - booking, 12500000000);
    await expectLater(
        store.addFxRate(companyId,
            currencyCode: 'USD', date: '2026-11-20', rateRial: 610000),
        throwsArgumentError);
  });
}
