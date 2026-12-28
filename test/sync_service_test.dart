import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/data/erp_v16_store.dart';
import 'package:saba_vip_contracting/data/portal_field_store.dart';
import 'package:saba_vip_contracting/data/sync_engine.dart';
import 'package:saba_vip_contracting/data/sync_service.dart';

class _FakeServer {
  _FakeServer(this.server) {
    server.listen(_handle);
  }

  final HttpServer server;
  final records = <Map<String, dynamic>>[];
  final keys = <String>{};
  var failPush = false;
  var invalidJson = false;
  var cursor = 0;

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}');

  Future<void> _handle(HttpRequest request) async {
    request.response.headers.contentType = ContentType.json;
    if (invalidJson && request.method == 'POST') {
      request.response.statusCode = 200;
      request.response.write('not-json');
      await request.response.close();
      return;
    }
    if (request.uri.path == '/api/v1/sync/push' && request.method == 'POST') {
      if (failPush) {
        request.response.statusCode = 503;
        request.response.write('{"error":"offline"}');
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
  late OfflineStore store;
  late int companyId;
  late int contractId;
  late _FakeServer server;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    temp = await Directory.systemTemp.createTemp('soora_sync_service_');
    final target = File('${temp.path}/device.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون همگام‌سازی میدانی');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'SYNC-F-1',
        title: 'پروژه آزمون همگام‌سازی',
        employer: 'کارفرما',
        contractor: 'پیمانکار',
        startDate: '2026-01-01',
        amountRial: 1000000,
      ),
    );
    server =
        _FakeServer(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  });

  tearDown(() async {
    await server.server.close(force: true);
    await store.db.close();
    await temp.delete(recursive: true);
  });

  SyncEngine engine() => SyncEngine(
        store,
        baseUri: server.base,
        token: 'token-a',
        companyId: companyId,
        deviceId: 'device-a',
      );

  test('without a server nothing is marked synced and queue stays pending',
      () async {
    final reportId = await store.recordFieldReport(
      companyId,
      contractId,
      reportDate: '2026-12-20',
      progressPercent: 10,
      notes: 'گزارش آفلاین',
    );
    final service = SyncService(store);
    expect(service.isConfigured, isFalse);
    await expectLater(service.syncAll(), throwsA(isA<StateError>()));
    final queue = await store.db.query('field_sync_queue');
    expect(queue.single['status'], 'PENDING');
    final report = await store.db
        .query('field_reports', where: 'id=?', whereArgs: [reportId]);
    expect(report.single['sync_status'], 'PENDING');
  });

  test('offline failure keeps rows failed, retry confirms after server accepts',
      () async {
    await store.recordFieldReport(
      companyId,
      contractId,
      reportDate: '2026-12-21',
      progressPercent: 20,
      notes: 'گزارش دوم',
    );
    final materialId = await store.requestFieldMaterial(
      companyId,
      contractId,
      itemName: 'سیمان',
      quantityMilli: 1000,
      requestedBy: 'سرپرست',
    );
    final http = engine();
    final service = SyncService(store, engine: http);
    server.failPush = true;
    await expectLater(service.syncAll(), throwsA(isA<SyncException>()));
    final failed = await store.db.query('field_sync_queue', orderBy: 'id ASC');
    expect(failed.every((row) => row['status'] == 'FAILED'), isTrue);
    expect(failed.every((row) => row['synced_at'] == null), isTrue);
    expect(failed.every((row) => (row['last_error'] as String).isNotEmpty),
        isTrue);
    expect(await store.fieldReports(companyId, contractId), hasLength(1));
    expect(
        (await store.fieldReports(companyId, contractId)).single['sync_status'],
        'PENDING');

    server.failPush = false;
    final result = await service.syncAll();
    expect(result.pushed, 2);
    expect(result.failed, 0);
    final synced = await store.db.query('field_sync_queue', orderBy: 'id ASC');
    expect(synced.every((row) => row['status'] == 'SYNCED'), isTrue);
    expect(synced.every((row) => row['synced_at'] != null), isTrue);
    final reports = await store.fieldReports(companyId, contractId);
    expect(reports.single['sync_status'], 'SYNCED');
    final material = await store.db.query('field_material_requests',
        where: 'id=?', whereArgs: [materialId]);
    expect(material.single['sync_status'], 'SYNCED');
    expect(server.records, hasLength(2));

    // A second run must not create duplicate server records.
    final again = await service.syncAll();
    expect(again.pushed, 0);
    expect(server.records, hasLength(2));
    http.close();
  });

  test('lost acknowledgement is deduplicated by client key on the server',
      () async {
    final http = engine();
    final service = SyncService(store, engine: http);
    await service.enqueue(
      entityType: 'field_report',
      entityId: 7,
      operation: 'CREATE',
      clientKey: 'client-key-once',
      payloadJson: '{"contractId":$contractId,"progress":5}',
    );
    await service.syncAll();
    expect(server.records, hasLength(1));
    // Simulate a device that never saw the acknowledgement: the same key is
    // sent again and the server reports it as a duplicate, not a new record.
    await store.db.update(
      'field_sync_queue',
      {'status': 'PENDING', 'synced_at': null},
      where: 'client_key=?',
      whereArgs: ['client-key-once'],
    );
    await store.db.update(
      'sync_outbox',
      {'status': 'PENDING', 'attempts': 0, 'synced_at': null},
      where: 'client_key=?',
      whereArgs: ['field:field_report:client-key-once'],
    );
    final retry = await service.syncAll();
    expect(retry.duplicates, 1);
    expect(retry.pushed, 0);
    expect(server.records, hasLength(1));
    final queue = await store.db.query('field_sync_queue',
        where: 'client_key=?', whereArgs: ['client-key-once']);
    expect(queue.single['status'], 'SYNCED');
    http.close();
  });

  test('invalid server response is a failure and is not marked synced',
      () async {
    await store.recordFieldReport(
      companyId,
      contractId,
      reportDate: '2026-12-22',
      progressPercent: 30,
      notes: 'پاسخ خراب',
    );
    final http = engine();
    final service = SyncService(store, engine: http);
    server.invalidJson = true;
    await expectLater(service.syncAll(), throwsA(isA<Exception>()));
    final queue = await store.db.query('field_sync_queue');
    expect(queue.single['status'], 'FAILED');
    expect(await store.db.query('sync_outbox'), isNotEmpty);
    final outbox = await store.db.query('sync_outbox');
    expect(outbox.single['status'], 'FAILED');
    expect(outbox.single['synced_at'], isNull);
    http.close();
  });

  test('two devices converge through the real HTTP engine', () async {
    final targetB = File('${temp.path}/device-b.sqlite');
    await File('assets/db/seed.sqlite').copy(targetB.path);
    final storeB = await OfflineStore.openAt(targetB.path);
    final companyB =
        await storeB.saveCompany(name: 'شرکت آزمون همگام‌سازی میدانی');
    expect(companyB, companyId);
    final engineA = engine();
    final serviceA = SyncService(store, engine: engineA);
    await store.recordFieldReport(
      companyId,
      contractId,
      reportDate: '2026-12-23',
      progressPercent: 40,
      notes: 'ثبت روی دستگاه اول',
    );
    await serviceA.syncAll();
    expect(server.records, hasLength(1));
    expect(server.records.single['entity_type'], 'field_report');

    final customerId =
        await store.addCustomer(companyId, name: 'مشتری دو دستگاهی');
    await engineA.enqueue(
      entityType: 'customers',
      entityId: customerId,
      operation: 'CREATE',
      payload: {'name': 'مشتری دو دستگاهی', 'company_id': companyId},
    );
    await engineA.sync();

    final engineB = SyncEngine(
      storeB,
      baseUri: server.base,
      token: 'token-b',
      companyId: companyId,
      deviceId: 'device-b',
    );
    final resultB = await engineB.sync();
    expect(resultB.failed, 0);
    final customers = await storeB.customers(companyId);
    expect(customers.map((c) => c['name']), contains('مشتری دو دستگاهی'));
    // Unsupported field entity on pull is recorded as a conflict, never lost.
    final conflicts = await engineB.openConflicts();
    expect(conflicts.map((c) => c['entity_type']), contains('field_report'));
    engineA.close();
    engineB.close();
    await storeB.db.close();
  });
}
