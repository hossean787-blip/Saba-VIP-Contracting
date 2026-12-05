import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/contracting_v15_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';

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
    temp = await Directory.systemTemp.createTemp('soora_insurance_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون بیمه');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'INS-1',
        title: 'پروژه آزمون بیمه',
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

  test('scenario 1: contract insurance to verified clearance certificate',
      () async {
    await store.saveInsuranceProfile(
      companyId,
      contractId,
      caseNo: 'CASE-1',
      workshopCode: 'WS-1',
      branchName: 'شعبه آزمون',
      contractType: 'پیمان',
      executionCategory: 'ابنیه',
      responsibleName: 'مسئول بیمه',
      employerMaterialsRial: 100000000,
    );
    final profile = await store.insuranceProfile(companyId, contractId);
    expect(profile!['case_no'], 'CASE-1');

    await store.addInsuranceRate(
      companyId,
      code: 'SS-CONTRACT',
      title: 'نرخ نمونه قابل تنظیم',
      rateBp: 700,
      baseMode: 'GROSS_MINUS_MATERIALS',
      effectiveFrom: '2026-01-01',
      sourceRef: 'سند تنظیمی آزمون/شماره ۱',
      version: 1,
    );
    final calc = await store.calculateInsurance(
      companyId,
      contractId,
      rateCode: 'SS-CONTRACT',
      asOfDate: '2026-06-01',
      grossWorkRial: 500000000,
      materialsRial: 100000000,
    );
    expect(calc.baseRial, 400000000);
    expect(calc.totalRial, 28000000);

    await expectLater(
      store.calculateInsurance(
        companyId,
        contractId,
        rateCode: 'SS-CONTRACT',
        asOfDate: '2025-01-01',
        grossWorkRial: 500000000,
      ),
      throwsA(isA<StateError>()),
    );

    final requestId = await store.createClearanceRequest(
      companyId,
      contractId,
      requestNo: 'CLR-1',
      requestDate: '2026-06-02',
      responsibleName: 'مسئول بیمه',
    );
    await store.transitionClearanceRequest(
      companyId,
      requestId,
      toStatus: 'SUBMITTED',
      eventDate: '2026-06-03',
    );
    await store.transitionClearanceRequest(
      companyId,
      requestId,
      toStatus: 'DEBT_ANNOUNCED',
      eventDate: '2026-06-10',
      note: 'بدهی اعلام شد',
    );

    final retentionId = await store.addRetention(
      companyId,
      contractId,
      kind: 'SOCIAL_SECURITY',
      title: 'سپرده بیمه',
      originalRial: 30000000,
      retainedRial: 30000000,
    );
    await expectLater(
      store.releaseRetention(
        companyId,
        retentionId,
        releaseDate: '2026-06-11',
        amountRial: 30000000,
      ),
      throwsA(isA<StateError>()),
    );

    final certId = await store.registerInsuranceCertificate(
      companyId,
      contractId,
      requestId: requestId,
      certificateNo: 'CERT-1',
      issueDate: '2026-06-12',
      debtRial: 28000000,
      paidRial: 28000000,
      receiptNo: 'R-1',
    );
    await store.verifyInsuranceCertificate(companyId, certId, 'VERIFIED');

    await store.releaseRetention(
      companyId,
      retentionId,
      releaseDate: '2026-06-13',
      amountRial: 30000000,
      approvedBy: 'مدیر مالی',
    );
    final retentions = await store.retentions(companyId, contractId);
    expect(retentions.single['status'], 'RELEASED');
  });

  test('scenario 2: closeout, final statement and settlement report', () async {
    await store.saveCloseoutStage(companyId, contractId,
        stage: 'PERMANENT_HANDOVER', stageDate: '2026-11-01', status: 'DONE');
    final statementId = await store.createFinalStatement(
      companyId,
      contractId,
      statementNo: 'FS-1',
      statementDate: '2026-11-02',
      grossRial: 900000000,
      previousStatementsRial: 0,
      deductionsRial: 10000000,
      lines: [
        {'title': 'کارکرد قطعی', 'kind': 'WORK', 'amount_rial': 900000000},
        {'title': 'کسورات', 'kind': 'DEDUCTION', 'amount_rial': 10000000},
      ],
    );
    await store.approveFinalStatement(companyId, statementId, 'مدیر پروژه');
    final statements = await store.finalStatements(companyId, contractId);
    expect(statements.single['status'], 'APPROVED');
    expect(statements.single['net_payable_rial'], 890000000);

    await store.addRetention(
      companyId,
      contractId,
      kind: 'GOOD_PERFORMANCE',
      title: 'حسن انجام کار',
      originalRial: 50000000,
      retainedRial: 50000000,
    );
    final goodPerf = (await store.retentions(companyId, contractId)).single;
    await store.releaseRetention(
      companyId,
      goodPerf['id'] as int,
      releaseDate: '2026-11-03',
      amountRial: 50000000,
      approvedBy: 'مدیر پروژه',
    );
    final report = await store.finalSettlementReport(companyId, contractId);
    expect(report.contractAmountRial, 1000000000);
    expect(report.openRetentions, 0);
    // No certificate exists, so the contract is not closeable yet.
    expect(report.canClose, isFalse);
  });

  test('scenario 4: payroll run and approval', () async {
    final employeeId = await store.addEmployee(
      companyId,
      fullName: 'کارمند آزمون',
      nationalId: '0012345678',
      jobTitle: 'مهندس',
      baseSalaryRial: 200000000,
      hireDate: '2026-01-01',
    );
    final runId = await store.createPayrollRun(companyId, '2026-06', [
      {
        'employee_id': employeeId,
        'gross_rial': 200000000,
        'insurance_employee_rial': 14000000,
        'tax_rial': 10000000,
        'other_deductions_rial': 0,
      }
    ]);
    await store.approvePayrollRun(companyId, runId, 'مدیر منابع انسانی');
    final runs = await store.payrollRuns(companyId);
    expect(runs.single['status'], 'APPROVED');
    expect(runs.single['total_net_rial'], 176000000);
  });

  test('HSE incident is scoped to the contract', () async {
    await store.addHseIncident(
      companyId,
      contractId,
      incidentDate: '2026-06-01',
      kind: 'NEAR_MISS',
      severity: 'HIGH',
      description: 'سقوط ابزار از ارتفاع',
    );
    final incidents = await store.hseIncidents(companyId, contractId);
    expect(incidents.single['severity'], 'HIGH');
  });
}
