import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/finance/expense_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  late Directory temp;
  late String path;
  late OfflineStore store;
  late int contractId;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    temp = await Directory.systemTemp.createTemp('operator_v19_');
    path = '${temp.path}/saba.sqlite';
    await File('assets/db/seed.sqlite').copy(path);
    store = await OfflineStore.openAt(path);
    final companyId = await store.saveCompany(name: 'شرکت آزمون کاربر');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'OP-1',
        title: 'پروژه آزمون کاربر',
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

  Future<String> latestAuditActor() async {
    final rows = await store.db.query('audit_log',
        orderBy: 'id DESC', limit: 1, where: "entity_type = 'expenses'");
    final detail = jsonDecode(rows.single['detail'] as String) as Map;
    return detail['actor'] as String;
  }

  test('schema is v19 and operator name is stored in encrypted SQLite',
      () async {
    final version = await store.db.rawQuery('PRAGMA user_version');
    expect(version.first['user_version'], 20);
    expect(await store.operatorName(), isNull);
    await store.setOperatorName('  مریم رضایی  ');
    expect(await store.operatorName(), 'مریم رضایی');
    await store.db.close();

    // Survives closing and reopening the database.
    store = await OfflineStore.openAt(path);
    expect(await store.operatorName(), 'مریم رضایی');
    await expectLater(store.setOperatorName('x' * 121), throwsArgumentError);
    await store.setOperatorName('');
    expect(await store.operatorName(), isNull);
  });

  test('financial audit uses the real operator name, not generic system',
      () async {
    final expenseId = await store.addExpenseWithPayment(
      contractId,
      amountRial: 1000000,
      date: '2026-11-02',
      expenseDetail: const ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان کارگاه',
        counterpartyName: 'فروشنده مصالح',
      ),
    );
    await store.updateExpense(
      contractId,
      expenseId,
      amountRial: 1200000,
      date: '2026-11-02',
      expenseDetail: ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان کارگاه',
        counterpartyName: 'فروشنده مصالح',
      ),
      reason: 'اصلاح مبلغ',
    );
    expect(await latestAuditActor(), 'سیستم');

    await store.setOperatorName('مریم رضایی');
    await store.updateExpense(
      contractId,
      expenseId,
      amountRial: 1300000,
      date: '2026-11-02',
      expenseDetail: ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان کارگاه',
        counterpartyName: 'فروشنده مصالح',
      ),
      reason: 'اصلاح دوباره',
    );
    expect(await latestAuditActor(), 'مریم رضایی');

    // An explicit actor from the caller still wins over the saved name.
    await store.updateExpense(
      contractId,
      expenseId,
      amountRial: 1400000,
      date: '2026-11-02',
      expenseDetail: ExpenseDetail(
        categoryCode: 'materials',
        detailTitle: 'سیمان کارگاه',
        counterpartyName: 'فروشنده مصالح',
      ),
      reason: 'اصلاح با کاربر صریح',
      actor: 'حسابدار مهمان',
    );
    expect(await latestAuditActor(), 'حسابدار مهمان');
  });
}
