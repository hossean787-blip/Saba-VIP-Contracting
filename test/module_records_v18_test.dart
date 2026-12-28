import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/modules/commercial_modules.dart';
import 'package:saba_vip_contracting/modules/hse_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  sqflite.databaseFactory = databaseFactoryFfi;

  Future<OfflineStore> openFresh() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final dir = await Directory.systemTemp.createTemp('module_records_v18');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/saba_contracting_v1.sqlite';
    File(path)
        .writeAsBytesSync(File('assets/db/seed.sqlite').readAsBytesSync());
    return OfflineStore.openAt(path);
  }

  test('v18 moves legacy plaintext records into SQLite and drops prefs copy',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'commercial_invoices': jsonEncode([
        {
          'id': 1,
          'customer': 'مشتری آزمون',
          'amount_rial': 1250000,
          'date': '2026-12-01',
          'paid': true,
        }
      ]),
      'commercial_payroll': jsonEncode([
        {
          'id': 2,
          'employee': 'کارمند آزمون',
          'amount_rial': 9000000,
          'month': '2026-12',
          'paid': false,
        }
      ]),
      'commercial_assets': jsonEncode([
        {
          'id': 3,
          'name': 'لودر آزمون',
          'cost_rial': 50000000000,
          'acquired_date': '2026-01-15',
        }
      ]),
      'hse_incidents_v1': jsonEncode([
        {
          'id': 4,
          'date': '2026-12-02',
          'type': 'NEAR_MISS',
          'severity': 'HIGH',
          'description': 'سقوط مصالح',
          'location': 'کارگاه ۱',
        }
      ]),
    });
    final dir = await Directory.systemTemp.createTemp('module_legacy');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/saba_contracting_v1.sqlite';
    File(path)
        .writeAsBytesSync(File('assets/db/seed.sqlite').readAsBytesSync());

    final store = await OfflineStore.openAt(path);
    addTearDown(() => store.db.close());

    expect((await store.db.rawQuery('PRAGMA user_version')).first.values.first,
        20);

    final invoices = await CommercialModuleStore(store.db).loadInvoices();
    expect(invoices.single.customer, 'مشتری آزمون');
    expect(invoices.single.amountRial, 1250000);
    expect(invoices.single.paid, isTrue);
    final payroll = await CommercialModuleStore(store.db).loadPayroll();
    expect(payroll.single.employee, 'کارمند آزمون');
    expect(payroll.single.month, '2026-12');
    final assets = await CommercialModuleStore(store.db).loadAssets();
    expect(assets.single.name, 'لودر آزمون');
    expect(assets.single.costRial, 50000000000);
    final incidents = await HseStore(store.db).load();
    expect(incidents.single.description, 'سقوط مصالح');
    expect(incidents.single.location, 'کارگاه ۱');

    // The plaintext copies are gone only after the rows are in SQLite.
    final prefs = await SharedPreferences.getInstance();
    for (final key in OfflineStore.legacyModulePreferenceKeys) {
      expect(prefs.containsKey(key), isFalse, reason: key);
    }
  });

  test(
      'broken legacy JSON leaves prefs and database untouched and does not block',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'commercial_invoices': '{not valid json',
    });
    final dir = await Directory.systemTemp.createTemp('module_legacy_bad');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/saba_contracting_v1.sqlite';
    File(path)
        .writeAsBytesSync(File('assets/db/seed.sqlite').readAsBytesSync());

    final store = await OfflineStore.openAt(path);
    addTearDown(() => store.db.close());

    expect(await CommercialModuleStore(store.db).loadInvoices(), isEmpty);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('commercial_invoices'), '{not valid json');
  });

  test('store saves and reloads module records from SQLite', () async {
    final store = await openFresh();
    addTearDown(() => store.db.close());
    await CommercialModuleStore(store.db).saveInvoices(const [
      SalesInvoice(
          id: 1,
          customer: 'الف',
          amountRial: 1000,
          date: '2026-12-05',
          paid: true),
      SalesInvoice(id: 2, customer: 'ب', amountRial: 2000, date: '2026-12-06'),
    ]);
    await HseStore(store.db).add(const HseIncident(
      id: 1,
      date: '2026-12-05',
      type: 'INCIDENT',
      severity: 'LOW',
      description: 'شرح',
    ));
    final invoices = await CommercialModuleStore(store.db).loadInvoices();
    expect(invoices.length, 2);
    expect(invoices.first.paid, isTrue);
    expect(invoices.last.amountRial, 2000);
    expect((await HseStore(store.db).load()).single.description, 'شرح');
  });

  test('database schema rejects invalid monetary and HSE rows', () async {
    final store = await openFresh();
    addTearDown(() => store.db.close());
    await expectLater(
      store.db.insert('commercial_invoices', {
        'id': 1,
        'customer': 'منفی',
        'amount_rial': -1,
        'date': '2026-12-05',
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );
    await expectLater(
      store.db.insert('commercial_hse_incidents', {
        'id': 1,
        'date': '2026-12-05',
        'type': 'INCIDENT',
        'severity': 'UNKNOWN',
        'description': 'شرح',
      }),
      throwsA(isA<sqflite.DatabaseException>()),
    );
  });
}
