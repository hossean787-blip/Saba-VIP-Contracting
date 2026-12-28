import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/data/portal_field_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late OfflineStore store;
  late int companyId;
  late int contractA;
  late int contractB;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('soora_portal_field_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون پرتال');
    contractA = await store.saveContract(
      companyId,
      ContractDraft(
          number: 'C-A',
          title: 'پروژه A',
          employer: 'کارفرما',
          contractor: 'شرکت آزمون پرتال',
          startDate: '2026-11-01',
          amountRial: 50000000),
    );
    contractB = await store.saveContract(
      companyId,
      ContractDraft(
          number: 'C-B',
          title: 'پروژه B',
          employer: 'کارفرما',
          contractor: 'شرکت آزمون پرتال',
          startDate: '2026-11-01',
          amountRial: 60000000),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('scenario 7: portal user sees only granted contracts and data',
      () async {
    final userId = await store.createPortalUser(
      companyId: companyId,
      username: 'client_a',
      password: 'StrongPass123',
      displayName: 'کارفرمای A',
      role: 'CLIENT',
    );
    await store.grantPortalContract(userId, contractA, permission: 'UPLOAD');

    final contracts = await store.portalContracts(userId);
    expect(contracts.map((row) => row['id']), [contractA]);
    expect(await store.portalCanAccess(userId, contractA), isTrue);
    expect(await store.portalCanAccess(userId, contractB), isFalse);

    await expectLater(
      store.portalStatements(userId, contractB),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      store.portalFinancialSummary(userId, contractB),
      throwsA(isA<StateError>()),
    );

    final documentId = await store.addPortalDocument(
      userId,
      contractA,
      fileName: 'صورت وضعیت.pdf',
      mimeType: 'application/pdf',
      content: Uint8List.fromList(List<int>.generate(120, (i) => i)),
    );
    expect(documentId, greaterThan(0));
    final documents = await store.portalDocuments(userId, contractA);
    expect(documents.single['file_name'], 'صورت وضعیت.pdf');

    await expectLater(
      store.addPortalDocument(
        userId,
        contractB,
        fileName: 'forbidden.pdf',
        mimeType: 'application/pdf',
        content: Uint8List.fromList([1, 2, 3]),
      ),
      throwsA(isA<StateError>()),
    );

    final requestId = await store.addPortalRequest(
      userId,
      contractA,
      type: 'SETTLEMENT',
      title: 'درخواست تسویه مرحله اول',
      amountRial: 10000000,
    );
    expect(requestId, greaterThan(0));
    final requests = await store.portalRequests(userId, contractId: contractA);
    expect(requests.single['request_type'], 'SETTLEMENT');

    await store.addPortalMessage(
      userId,
      contractA,
      senderRole: 'PORTAL',
      body: 'مدارک تکمیل شد.',
    );
    expect((await store.portalMessages(userId, contractA)).single['body'],
        'مدارک تکمیل شد.');

    final notifications = await store.portalNotifications(userId);
    expect(notifications, isNotEmpty);
    await store.markPortalNotificationRead(
        userId, notifications.first['id'] as int);

    final token = await store.loginPortalUser('client_a', 'StrongPass123');
    expect(await store.portalUserIdForToken(token), userId);
    await store.revokePortalSession(token);
    expect(await store.portalUserIdForToken(token), isNull);
  });

  test('scenario 10: offline field report syncs once', () async {
    final reportId = await store.recordFieldReport(
      companyId,
      contractA,
      reportDate: '2026-11-20',
      weather: 'آفتابی',
      progressPercent: 35,
      notes: 'ثبت آفلاین',
      createdBy: 'سرپرست کارگاه',
      clientReportId: 'offline-report-1',
    );
    expect(reportId, greaterThan(0));

    final duplicateId = await store.recordFieldReport(
      companyId,
      contractA,
      reportDate: '2026-11-20',
      progressPercent: 99,
      clientReportId: 'offline-report-1',
    );
    expect(duplicateId, reportId);

    final photoId = await store.addFieldReportPhoto(
      reportId,
      fileName: 'photo.jpg',
      mimeType: 'image/jpeg',
      content: Uint8List.fromList(List<int>.generate(64, (i) => i)),
      latitude: 35.7,
      longitude: 51.4,
    );
    expect(photoId, greaterThan(0));

    await store.addFieldAttendance(
      reportId,
      personName: 'علی محمدی',
      role: 'اپراتور',
      status: 'PRESENT',
      hoursMilli: 8000,
    );

    final materialId = await store.requestFieldMaterial(
      companyId,
      contractA,
      itemName: 'سیمان',
      quantityMilli: 50000,
      neededBy: '2026-11-25',
      requestedBy: 'سرپرست کارگاه',
      clientRequestId: 'mat-1',
    );
    expect(materialId, greaterThan(0));
    expect(
      await store.requestFieldMaterial(
        companyId,
        contractA,
        itemName: 'سیمان تکراری',
        clientRequestId: 'mat-1',
      ),
      materialId,
    );

    await store.reportFieldDefect(
      companyId,
      contractA,
      title: 'ترک در بتن',
      severity: 'MEDIUM',
      reportedAt: '2026-11-20',
    );
    await store.reportFieldObstacle(
      companyId,
      contractA,
      title: 'تأخیر تأمین میلگرد',
      impactDays: 3,
      impactCostRial: 1000000,
      reportedAt: '2026-11-20',
    );
    await store.reportFieldIncident(
      companyId,
      contractA,
      title: 'حادثه جزئی',
      severity: 'LOW',
      occurredAt: '2026-11-20',
      reportedAt: '2026-11-20',
    );
    await store.addFieldMinutes(
      companyId,
      contractA,
      meetingDate: '2026-11-20',
      title: 'جلسه کارگاهی',
      attendees: 'مدیر پروژه، سرپرست',
      decisions: 'ادامه بتن‌ریزی',
    );

    // Queued operations stay pending until a real server confirms them.
    expect((await store.pendingFieldSync(companyId)).length,
        greaterThanOrEqualTo(2));
    expect((await store.pendingFieldSync(companyId)).length,
        greaterThanOrEqualTo(2));

    final reports = await store.fieldReports(companyId, contractA);
    expect(reports.single['sync_status'], 'PENDING');
    final materials = await store.db.query('field_material_requests',
        where: 'company_id=?', whereArgs: [companyId]);
    expect(materials.single['sync_status'], 'PENDING');
  });

  test('scenario 7 access control blocks cross-contract portal access',
      () async {
    final userId = await store.createPortalUser(
      username: 'viewer',
      password: 'StrongPass123',
      displayName: 'مشاهده‌گر',
    );
    await store.grantPortalContract(userId, contractA, permission: 'VIEW');
    await expectLater(
      store.addPortalRequest(userId, contractB,
          type: 'OTHER', title: 'غیرمجاز'),
      throwsA(isA<StateError>()),
    );
    await expectLater(
      store.addPortalMessage(userId, contractB,
          senderRole: 'PORTAL', body: 'غیرمجاز'),
      throwsA(isA<StateError>()),
    );
  });
}
