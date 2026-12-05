import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'package:soora_portal_server/api.dart';
import 'package:soora_portal_server/db.dart';
import 'package:soora_portal_server/store.dart';

Future<ApiResponse> call(
  PortalApi api,
  String method,
  String path, {
  Map<String, dynamic>? body,
  Map<String, String> query = const {},
  String? token,
}) {
  return api.dispatch(
    method: method,
    path: path,
    query: query,
    bodyText: body == null ? '' : jsonEncode(body),
    authorization: token == null ? null : 'Bearer $token',
  );
}

Future<String> login(
  PortalApi api,
  int companyId,
  String user,
  String password,
) async {
  final response = await call(
    api,
    'POST',
    '/api/v1/auth/login',
    body: {
      'company_id': companyId,
      'username': user,
      'password': password,
      'device_id': 'test-device',
    },
  );
  expect(response.status, 200, reason: jsonEncode(response.body));
  return response.body['token'] as String;
}

void main() {
  late PortalStore store;
  late PortalApi api;
  late int companyA;
  late int companyB;
  const secret = 'test-secret-with-at-least-32-characters-long';

  setUp(() {
    store = PortalStore.inMemory();
    api = PortalApi(store: store, secret: secret);
    companyA = store.createCompany('شرکت الف');
    companyB = store.createCompany('شرکت ب');
    store.createUser(
      companyId: companyA,
      username: 'admin',
      password: 'AdminPassword123',
      role: 'COMPANY_ADMIN',
    );
    store.createUser(
      companyId: companyA,
      username: 'restricted',
      password: 'RestrictedPass123',
      role: 'RESTRICTED',
    );
    store.createUser(
      companyId: companyB,
      username: 'other',
      password: 'OtherCompany123',
      role: 'COMPANY_ADMIN',
    );
    store.seedContract(companyA, 10, 'قرارداد الف', 1000);
    store.seedContract(companyA, 11, 'قرارداد دوم', 2000);
  });

  tearDown(() => store.close());

  test(
    'login succeeds with valid credentials and rejects invalid ones',
    () async {
      final token = await login(api, companyA, 'admin', 'AdminPassword123');
      final me = await call(api, 'GET', '/api/v1/me', token: token);
      expect(me.status, 200);
      expect(me.body['user']['company_id'], companyA);

      final wrong = await call(
        api,
        'POST',
        '/api/v1/auth/login',
        body: {
          'company_id': companyA,
          'username': 'admin',
          'password': 'WrongPassword123',
        },
      );
      expect(wrong.status, 401);
      expect(wrong.body['error'], 'invalid_credentials');
    },
  );

  test('five failed logins lock the account', () async {
    for (var i = 0; i < 5; i++) {
      await call(
        api,
        'POST',
        '/api/v1/auth/login',
        body: {
          'company_id': companyA,
          'username': 'admin',
          'password': 'WrongPassword123',
        },
      );
    }
    final locked = await call(
      api,
      'POST',
      '/api/v1/auth/login',
      body: {
        'company_id': companyA,
        'username': 'admin',
        'password': 'AdminPassword123',
      },
    );
    expect(locked.status, 401);
    expect(locked.body['error'], 'user_locked');
  });

  test('logout revokes the session', () async {
    final token = await login(api, companyA, 'admin', 'AdminPassword123');
    final logout = await call(api, 'POST', '/api/v1/auth/logout', token: token);
    expect(logout.status, 200);
    final me = await call(api, 'GET', '/api/v1/me', token: token);
    expect(me.status, 401);
  });

  test('company isolation rejects a foreign company id', () async {
    final token = await login(api, companyA, 'admin', 'AdminPassword123');
    final push = await call(
      api,
      'POST',
      '/api/v1/sync/push',
      token: token,
      body: {'company_id': companyB, 'device_id': 'd1', 'records': <dynamic>[]},
    );
    expect(push.status, 403);
    expect(push.body['error'], 'company_scope_denied');
    final pull = await call(
      api,
      'GET',
      '/api/v1/sync/pull',
      token: token,
      query: {'company_id': '$companyB', 'since': '0'},
    );
    expect(pull.status, 403);
  });

  test(
    'sync push is idempotent and pull returns the accepted records',
    () async {
      final token = await login(api, companyA, 'admin', 'AdminPassword123');
      final record = {
        'client_key': 'client-key-1',
        'entity_type': 'customers',
        'entity_id': 1,
        'operation': 'CREATE',
        'payload': {'name': 'مشتری', 'company_id': companyA},
      };
      final first = await call(
        api,
        'POST',
        '/api/v1/sync/push',
        token: token,
        body: {
          'company_id': companyA,
          'device_id': 'device-a',
          'records': [record],
        },
      );
      expect(first.status, 200);
      expect((first.body['accepted'] as List).length, 1);
      expect(first.body['duplicates'], isEmpty);

      final second = await call(
        api,
        'POST',
        '/api/v1/sync/push',
        token: token,
        body: {
          'company_id': companyA,
          'device_id': 'device-a',
          'records': [record],
        },
      );
      expect((second.body['accepted'] as List), isEmpty);
      expect(second.body['duplicates'], ['client-key-1']);

      final pull = await call(
        api,
        'GET',
        '/api/v1/sync/pull',
        token: token,
        query: {'company_id': '$companyA', 'since': '0'},
      );
      expect(pull.status, 200);
      expect((pull.body['records'] as List).length, 1);
      expect(
        (pull.body['records'] as List).first['client_key'],
        'client-key-1',
      );
    },
  );

  test('a changed financial record is a conflict, not an overwrite', () async {
    final token = await login(api, companyA, 'admin', 'AdminPassword123');
    await call(
      api,
      'POST',
      '/api/v1/sync/push',
      token: token,
      body: {
        'company_id': companyA,
        'device_id': 'a',
        'records': [
          {
            'client_key': 'pay-1',
            'entity_type': 'payments',
            'entity_id': 5,
            'operation': 'CREATE',
            'payload': {'contract_id': 10, 'amount_rial': 1000},
          },
        ],
      },
    );
    final conflict = await call(
      api,
      'POST',
      '/api/v1/sync/push',
      token: token,
      body: {
        'company_id': companyA,
        'device_id': 'b',
        'records': [
          {
            'client_key': 'pay-1b',
            'entity_type': 'payments',
            'entity_id': 5,
            'operation': 'UPDATE',
            'payload': {'contract_id': 10, 'amount_rial': 2000},
          },
        ],
      },
    );
    expect((conflict.body['conflicts'] as List).length, 1);
    expect(
      (conflict.body['conflicts'] as List).first['reason'],
      'financial_record_conflict',
    );
  });

  test(
    'role without SYNC cannot push, granted contracts filter the pull',
    () async {
      final restricted = await login(
        api,
        companyA,
        'restricted',
        'RestrictedPass123',
      );
      final denied = await call(
        api,
        'POST',
        '/api/v1/sync/push',
        token: restricted,
        body: {
          'company_id': companyA,
          'device_id': 'r',
          'records': [
            {
              'client_key': 'r-1',
              'entity_type': 'customers',
              'entity_id': 1,
              'operation': 'CREATE',
              'payload': {'name': 'x', 'contract_id': 10},
            },
          ],
        },
      );
      expect(denied.status, 403);

      final admin = await login(api, companyA, 'admin', 'AdminPassword123');
      await call(
        api,
        'POST',
        '/api/v1/sync/push',
        token: admin,
        body: {
          'company_id': companyA,
          'device_id': 'a',
          'records': [
            {
              'client_key': 'c-10',
              'entity_type': 'customers',
              'entity_id': 1,
              'operation': 'CREATE',
              'payload': {'name': 'granted', 'contract_id': 10},
            },
            {
              'client_key': 'c-11',
              'entity_type': 'customers',
              'entity_id': 2,
              'operation': 'CREATE',
              'payload': {'name': 'hidden', 'contract_id': 11},
            },
          ],
        },
      );
      final restrictedUser = store.getUser(companyA, 'restricted')!;
      store.grantContract(restrictedUser.id, 10);
      final pull = await call(
        api,
        'GET',
        '/api/v1/sync/pull',
        token: restricted,
        query: {'company_id': '$companyA', 'since': '0'},
      );
      expect(pull.status, 200);
      final records = pull.body['records'] as List;
      expect(records.length, 1);
      expect(records.first['client_key'], 'c-10');
    },
  );

  test('audit trail is restricted to administrators', () async {
    final restricted = await login(
      api,
      companyA,
      'restricted',
      'RestrictedPass123',
    );
    final denied = await call(api, 'GET', '/api/v1/audit', token: restricted);
    expect(denied.status, 403);
    final token = await login(api, companyA, 'admin', 'AdminPassword123');
    final allowed = await call(api, 'GET', '/api/v1/audit', token: token);
    expect(allowed.status, 200);
    expect((allowed.body['events'] as List), isNotEmpty);
  });

  test('database backup and restore preserve committed data', () async {
    final dir = await Directory.systemTemp.createTemp('soora_server_backup_');
    try {
      final live = '${dir.path}/live.sqlite';
      final backup = '${dir.path}/backup.sqlite';
      final database = ServerDatabase.open(live);
      final persistent = PortalStore(database);
      final companyId = persistent.createCompany('شرکت پشتیبان');
      persistent.createUser(
        companyId: companyId,
        username: 'backup-admin',
        password: 'BackupPassword123',
        role: 'COMPANY_ADMIN',
      );
      persistent.seedContract(companyId, 99, 'قرارداد پشتیبان', 5000);
      persistent.backup(backup);
      persistent.close();
      expect(File(backup).existsSync(), isTrue);

      final restoredLive = '${dir.path}/restored-live.sqlite';
      File(live).copySync(restoredLive);
      ServerDatabase.restoreFrom(backup, restoredLive);
      final restored = PortalStore.open(restoredLive);
      try {
        final user = restored.getUser(companyId, 'backup-admin');
        expect(user, isNotNull);
        final contracts = restored.database.select(
          'SELECT id FROM contracts WHERE company_id=?',
          [companyId],
        );
        expect(contracts.length, 1);
        final check =
            restored.database
                .select('PRAGMA integrity_check')
                .first
                .values
                .first;
        expect(check, 'ok');
      } finally {
        restored.close();
      }
    } finally {
      await dir.delete(recursive: true);
    }
  });
}
