import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/erp_v16_store.dart';
import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/data/sync_engine.dart';

class _FakeServer {
  _FakeServer(this.server) {
    server.listen(_handle);
  }

  final HttpServer server;
  final records = <Map<String, dynamic>>[];
  final keys = <String>{};
  var failPush = false;
  var cursor = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> _handle(HttpRequest request) async {
    request.response.headers.contentType = ContentType.json;
    if (request.uri.path == '/api/v1/sync/push' && request.method == 'POST') {
      if (failPush) {
        request.response.statusCode = 500;
        request.response.write('{"error":"temporary"}');
        await request.response.close();
        return;
      }
      final body = jsonDecode(await utf8.decoder.bind(request).join())
          as Map<String, dynamic>;
      final accepted = <Map<String, dynamic>>[];
      final duplicates = <String>[];
      for (final raw in body['records'] as List) {
        final record = (raw as Map).cast<String, dynamic>();
        final key = record['client_key'] as String;
        if (!keys.add(key)) {
          duplicates.add(key);
          continue;
        }
        cursor++;
        records.add({...record, 'id': cursor});
        accepted.add({'client_key': key, 'revision': cursor});
      }
      request.response.write(jsonEncode({
        'accepted': accepted,
        'duplicates': duplicates,
        'conflicts': [],
        'cursor': cursor,
      }));
      await request.response.close();
      return;
    }
    if (request.uri.path == '/api/v1/sync/pull' && request.method == 'GET') {
      final since =
          int.tryParse(request.uri.queryParameters['since'] ?? '') ?? 0;
      final visible = records.where((r) => (r['id'] as int) > since).toList();
      request.response.write(jsonEncode({
        'records': visible,
        'cursor': visible.isEmpty ? since : visible.last['id'],
      }));
      await request.response.close();
      return;
    }
    request.response.statusCode = 404;
    request.response.write('{}');
    await request.response.close();
  }
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late OfflineStore storeA;
  late OfflineStore storeB;
  late int companyId;
  late _FakeServer server;

  Future<OfflineStore> openStore(String name) async {
    final target = File('${temp.path}/$name.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    return OfflineStore.openAt(target.path);
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('soora_v16_sync_');
    storeA = await openStore('device-a');
    storeB = await openStore('device-b');
    companyId = await storeA.saveCompany(name: 'شرکت آزمون همگام‌سازی');
    final bCompany = await storeB.saveCompany(name: 'شرکت آزمون همگام‌سازی');
    expect(bCompany, companyId);
    server =
        _FakeServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  });

  tearDown(() async {
    await server.server.close(force: true);
    await storeA.db.close();
    await storeB.db.close();
    await temp.delete(recursive: true);
  });

  test('offline records reach a second device with no duplicates', () async {
    final engineA = SyncEngine(
      storeA,
      baseUri: server.base,
      token: 'token-a',
      companyId: companyId,
      deviceId: 'device-a',
    );
    final customerId =
        await storeA.addCustomer(companyId, name: 'مشتری آفلاین');
    await engineA.enqueue(
      entityType: 'customers',
      entityId: customerId,
      operation: 'CREATE',
      payload: {'name': 'مشتری آفلاین', 'company_id': companyId},
    );
    final secondId = await storeA.addCustomer(companyId, name: 'مشتری دوم');
    await engineA.enqueue(
      entityType: 'customers',
      entityId: secondId,
      operation: 'CREATE',
      payload: {'name': 'مشتری دوم', 'company_id': companyId},
    );

    final resultA = await engineA.sync();
    expect(resultA.pushed, 2);
    expect(resultA.failed, 0);
    expect(resultA.clean, isTrue);
    final outbox = await engineA.outbox();
    expect(outbox.every((row) => row['status'] == 'SYNCED'), isTrue);

    final engineB = SyncEngine(
      storeB,
      baseUri: server.base,
      token: 'token-b',
      companyId: companyId,
      deviceId: 'device-b',
    );
    final resultB = await engineB.sync();
    expect(resultB.pulled, 2);
    expect(resultB.applied, 2);
    final customers = await storeB.customers(companyId);
    expect(customers.map((c) => c['name']),
        containsAll(['مشتری آفلاین', 'مشتری دوم']));

    // A second pull applies nothing twice.
    final again = await engineB.sync();
    expect(again.pulled, 0);
    expect((await storeB.customers(companyId)).length, 2);
  });

  test('a temporary network failure is recorded and retried', () async {
    final engine = SyncEngine(
      storeA,
      baseUri: server.base,
      token: 'token-a',
      companyId: companyId,
      deviceId: 'device-a',
    );
    final id = await storeA.addCustomer(companyId, name: 'مشتری تلاش مجدد');
    await engine.enqueue(
      entityType: 'customers',
      entityId: id,
      operation: 'CREATE',
      payload: {'name': 'مشتری تلاش مجدد', 'company_id': companyId},
    );
    server.failPush = true;
    await expectLater(engine.sync(), throwsA(isA<SyncException>()));
    final failed = await engine.outbox();
    expect(failed.single['status'], 'FAILED');
    expect(failed.single['attempts'], 1);
    expect(failed.single['last_error'], contains('500'));

    server.failPush = false;
    final retried = await engine.sync();
    expect(retried.pushed, 1);
    expect((await engine.outbox()).single['status'], 'SYNCED');
  });

  test('financial updates from another device are preserved as conflicts',
      () async {
    final contractId = await storeB.saveContract(
      companyId,
      const ContractDraft(
        number: 'SYNC-C-1',
        title: 'قرارداد همگام',
        employer: 'کارفرما',
        contractor: 'پیمانکار',
        startDate: '2026-01-01',
        amountRial: 1000000,
      ),
    );
    final paymentId = await storeB.db.insert('payments', {
      'contract_id': contractId,
      'payment_date': '2026-02-01',
      'amount_rial': 500000,
      'payment_method': 'TRANSFER',
      'memo': 'پرداخت محلی',
    });
    final engineB = SyncEngine(
      storeB,
      baseUri: server.base,
      token: 'token-b',
      companyId: companyId,
      deviceId: 'device-b',
    );
    final applied = await engineB.applyRemoteRecord({
      'client_key': 'remote-key-1',
      'entity_type': 'payments',
      'entity_id': paymentId,
      'operation': 'UPDATE',
      'payload': {
        'amount_rial': 900000,
        'memo': 'تغییر از دستگاه دیگر',
        'company_id': companyId,
      },
    });
    expect(applied, isFalse);
    final payment = await storeB.db
        .query('payments', where: 'id=?', whereArgs: [paymentId]);
    expect(payment.single['amount_rial'], 500000);
    final conflicts = await engineB.openConflicts();
    expect(conflicts.length, 1);
    expect(conflicts.single['entity_type'], 'payments');
    await engineB.resolveConflict(
        conflicts.single['id'] as int, 'کاربر نسخه محلی را حفظ کرد');
    expect(await engineB.openConflicts(), isEmpty);
  });

  test('a non-financial update is applied to the local record', () async {
    final customerId = await storeA.addCustomer(companyId, name: 'مشتری قدیمی');
    final engineA = SyncEngine(
      storeA,
      baseUri: server.base,
      token: 'token-a',
      companyId: companyId,
      deviceId: 'device-a',
    );
    final applied = await engineA.applyRemoteRecord({
      'client_key': 'remote-key-2',
      'entity_type': 'customers',
      'entity_id': customerId,
      'operation': 'UPDATE',
      'payload': {'name': 'مشتری به‌روزشده', 'company_id': companyId},
    });
    expect(applied, isTrue);
    final row = await storeA.db
        .query('customers', where: 'id=?', whereArgs: [customerId]);
    expect(row.single['name'], 'مشتری به‌روزشده');
  });
}
