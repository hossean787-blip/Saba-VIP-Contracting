import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:saba_vip_contracting/budget/budget_model.dart';
import 'package:saba_vip_contracting/data/budget_store.dart';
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
    temp = await Directory.systemTemp.createTemp('soora_budget_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت بودجه آزمون');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'B-1',
        title: 'پروژه بودجه',
        employer: 'کارفرما',
        contractor: 'پیمانکار',
        startDate: '2026-11-01',
        amountRial: 50000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('v14 migration preserves old data and creates budget tables', () async {
    final version = await store.db.rawQuery('PRAGMA user_version');
    expect(version.single['user_version'], 14);
    final tables = (await store.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    )).map((row) => row['name']).toSet();
    expect(tables, containsAll(['contract_budgets', 'contract_budget_events']));
  });

  test('budget validates, scopes and aggregates real expenses', () async {
    final id = await store.addContractBudget(
      companyId,
      contractId,
      title: 'بودجه مصالح آبان',
      categoryCode: 'materials',
      budgetRial: 10000000,
      periodStart: '2026-11-01',
      periodEnd: '2026-11-30',
    );
    final rows = await store.contractBudgets(companyId, contractId);
    expect(rows.single['id'], id);
    expect(rows.single['actual_rial'], 0);

    await store.addExpenseWithPayment(
      contractId,
      amountRial: 2500000,
      paidRial: 1000000,
      date: '2026-11-15',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان',
        counterpartyName: 'فروشنده',
      ),
    );
    final updated = await store.contractBudgets(companyId, contractId);
    expect(updated.single['actual_rial'], 2500000);
    expect(updated.single['paid_rial'], 1000000);
    expect(
      budgetVarianceRial(
        budgetRial: updated.single['budget_rial'] as int,
        actualRial: updated.single['actual_rial'] as int,
      ),
      7500000,
    );
  });

  test('overlapping budget periods for the same category are rejected', () async {
    await store.addContractBudget(
      companyId,
      contractId,
      title: 'بودجه اول',
      categoryCode: 'materials',
      budgetRial: 1000000,
      periodStart: '2026-11-01',
      periodEnd: '2026-11-20',
    );
    await expectLater(
      store.addContractBudget(
        companyId,
        contractId,
        title: 'بودجه هم‌پوشان',
        categoryCode: 'materials',
        budgetRial: 2000000,
        periodStart: '2026-11-15',
        periodEnd: '2026-12-10',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('approved budget is immutable and close is recorded', () async {
    final id = await store.addContractBudget(
      companyId,
      contractId,
      title: 'بودجه کل',
      categoryCode: budgetCategoryAll,
      budgetRial: 20000000,
      periodStart: '2026-11-01',
      periodEnd: '2026-11-30',
    );
    await store.approveContractBudget(companyId, id);
    await expectLater(
      store.db.update('contract_budgets', {'budget_rial': 1},
          where: 'id=?', whereArgs: [id]),
      throwsA(isA<DatabaseException>()),
    );
    await store.closeContractBudget(companyId, id);
    final events = await store.contractBudgetEvents(companyId, id);
    expect(events.map((row) => row['event_type']).toList(),
        ['CREATED', 'APPROVED', 'CLOSED']);
  });

  test('budget cannot be created for another company contract', () async {
    final otherCompany = await store.saveCompany(name: 'شرکت دیگر');
    await expectLater(
      store.addContractBudget(
        otherCompany,
        contractId,
        title: 'بودجه نامعتبر',
        categoryCode: budgetCategoryAll,
        budgetRial: 1000,
        periodStart: '2026-11-01',
        periodEnd: '2026-11-30',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('budget arithmetic and validation reject invalid inputs', () {
    expect(
      budgetUsageRatio(budgetRial: 100, actualRial: 125),
      1.25,
    );
    expect(
      budgetVarianceRial(budgetRial: 100, actualRial: 125),
      -25,
    );
    expect(
      validateBudget(
        title: 'بودجه',
        categoryCode: 'materials',
        budgetRial: 100,
        periodStart: '2026-12-01',
        periodEnd: '2026-11-01',
      ),
      contains('شروع'),
    );
    expect(
      () => budgetUsageRatio(budgetRial: 0, actualRial: 0),
      throwsArgumentError,
    );
  });
}
