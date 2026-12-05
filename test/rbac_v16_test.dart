import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/offline_store.dart';
import 'package:saba_vip_contracting/security/rbac.dart';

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
    temp = await Directory.systemTemp.createTemp('soora_v16_rbac_');
    final target = File('${temp.path}/soora.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
    companyId = await store.saveCompany(name: 'شرکت آزمون دسترسی');
    contractId = await store.saveContract(
      companyId,
      const ContractDraft(
        number: 'RBAC-1',
        title: 'پروژه دسترسی',
        employer: 'کارفرما',
        contractor: 'پیمانکار',
        startDate: '2026-01-01',
        amountRial: 1000000,
      ),
    );
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('role policy separates view, create, approve and administration', () {
    expect(RbacPolicy.allows('COMPANY_ADMIN', Permission.manageUsers), isTrue);
    expect(RbacPolicy.allows('ACCOUNTANT', Permission.manageFinance), isTrue);
    expect(RbacPolicy.allows('ACCOUNTANT', Permission.delete), isFalse);
    expect(RbacPolicy.allows('WAREHOUSE_MANAGER', Permission.manageWarehouse),
        isTrue);
    expect(RbacPolicy.allows('RESTRICTED', Permission.create), isFalse);
    expect(RbacPolicy.allows('UNKNOWN_ROLE', Permission.view), isFalse);
    expect(
      () => RbacPolicy.require('CONTRACTOR', Permission.closePeriod),
      throwsA(isA<StateError>()),
    );
  });

  test('login, session authorization, lockout and audit trail', () async {
    final accountantId = await store.createCompanyUser(
      companyId,
      username: 'accountant',
      displayName: 'حسابدار',
      role: 'ACCOUNTANT',
      password: 'StrongPass123',
      actorRole: 'COMPANY_ADMIN',
    );
    expect(accountantId, greaterThan(0));

    final token = await store.login(
      companyId,
      username: 'accountant',
      password: 'StrongPass123',
      deviceId: 'device-1',
    );
    final user = await store.authorize(companyId, token);
    expect(user.role, 'ACCOUNTANT');
    expect(user.can(Permission.manageFinance), isTrue);
    await store.authorizeWithPermission(
        companyId, token, Permission.closePeriod);

    await expectLater(
      store.authorizeWithPermission(companyId, token, Permission.manageUsers),
      throwsA(isA<StateError>()),
    );

    // Sessions are revoked on logout and cannot be reused.
    await store.logout(companyId, token);
    await expectLater(
      store.authorize(companyId, token),
      throwsA(isA<AuthFailure>()),
    );

    // Five failed attempts lock the account.
    for (var i = 0; i < 5; i++) {
      await expectLater(
        store.login(companyId,
            username: 'accountant', password: 'WrongPass123'),
        throwsA(isA<AuthFailure>()),
      );
    }
    await expectLater(
      store.login(companyId, username: 'accountant', password: 'StrongPass123'),
      throwsA(predicate((e) => e is AuthFailure && e.code == 'user_locked')),
    );

    // Suspension is immediate for existing sessions.
    final second = await store.createCompanyUser(
      companyId,
      username: 'manager',
      displayName: 'مدیر پروژه',
      role: 'PROJECT_MANAGER',
      password: 'AnotherPass123',
    );
    final managerToken = await store.login(companyId,
        username: 'manager', password: 'AnotherPass123');
    await store.setUserStatus(companyId, second, 'SUSPENDED');
    await expectLater(
      store.authorize(companyId, managerToken),
      throwsA(isA<AuthFailure>()),
    );

    // Contract-level grants.
    await store.grantContractAccess(
        companyId, accountantId, contractId, 'VIEW');
    expect(await store.canAccessContract(companyId, accountantId, contractId),
        isTrue);
    expect(await store.canAccessContract(companyId, accountantId, 999999),
        isFalse);

    final audit = await store.auditTrail(companyId);
    expect(audit.any((row) => row['action'] == 'LOGIN_SUCCESS'), isTrue);
    expect(audit.any((row) => row['action'] == 'LOGIN_FAILED'), isTrue);
    expect(audit.any((row) => row['action'] == 'USER_STATUS'), isTrue);
  });
}
