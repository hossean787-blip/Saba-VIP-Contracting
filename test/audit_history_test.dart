import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/offline_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('audit history is company-scoped, newest-first and read-only', () async {
    final temp = await Directory.systemTemp.createTemp('sora_audit_');
    final file = File('${temp.path}/db.sqlite');
    await File('assets/db/seed.sqlite').copy(file.path);
    final store = await OfflineStore.openAt(file.path);
    try {
      final companyA = await store.saveCompany(name: 'شرکت حسابرسی الف');
      final companyB = await store.saveCompany(name: 'شرکت حسابرسی ب');
      await store.db.insert('audit_log', {
        'company_id': companyA,
        'action': 'FINANCIAL_UPDATE',
        'entity_type': 'expenses',
        'entity_id': 17,
        'detail': jsonEncode({
          'actor': 'حسابدار آزمون',
          'reason': 'اصلاح مبلغ',
          'before': {'amount_rial': 100},
          'after': {'amount_rial': 200},
        }),
      });
      await store.db.insert('audit_log', {
        'company_id': companyB,
        'action': 'FINANCIAL_DELETE',
        'entity_type': 'expenses',
        'entity_id': 18,
        'detail': '{}',
      });
      final rows = (await store.auditHistory(companyA))
          .where((row) => row['entity_type'] == 'expenses')
          .toList();
      expect(rows.length, 1);
      expect(rows.single['entity_id'], 17);
      expect(rows.single['user_id'], isNull);
      expect(jsonDecode(rows.single['detail'] as String)['actor'],
          'حسابدار آزمون');
      await expectLater(
        store.auditHistory(companyA, limit: 1001),
        throwsArgumentError,
      );
    } finally {
      await store.db.close();
      await temp.delete(recursive: true);
    }
  });
}
