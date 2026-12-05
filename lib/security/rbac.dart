import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';

import '../data/offline_store.dart';

/// Coarse permission vocabulary. Each permission is independent from the role
/// so the UI can hide actions and the data layer can still enforce them.
class Permission {
  static const view = 'VIEW';
  static const create = 'CREATE';
  static const edit = 'EDIT';
  static const approve = 'APPROVE';
  static const delete = 'DELETE';
  static const viewFinance = 'VIEW_FINANCE';
  static const manageFinance = 'MANAGE_FINANCE';
  static const manageContracts = 'MANAGE_CONTRACTS';
  static const manageProcurement = 'MANAGE_PROCUREMENT';
  static const manageWarehouse = 'MANAGE_WAREHOUSE';
  static const manageSite = 'MANAGE_SITE';
  static const inspect = 'INSPECT';
  static const closePeriod = 'CLOSE_PERIOD';
  static const manageUsers = 'MANAGE_USERS';
  static const viewAudit = 'VIEW_AUDIT';
  static const sync = 'SYNC';

  static const all = <String>[
    view,
    create,
    edit,
    approve,
    delete,
    viewFinance,
    manageFinance,
    manageContracts,
    manageProcurement,
    manageWarehouse,
    manageSite,
    inspect,
    closePeriod,
    manageUsers,
    viewAudit,
    sync,
  ];
}

const appRoles = <String>[
  'COMPANY_ADMIN',
  'PROJECT_MANAGER',
  'ACCOUNTANT',
  'FINANCE_OFFICER',
  'PROCUREMENT_OFFICER',
  'WAREHOUSE_MANAGER',
  'SITE_SUPERVISOR',
  'INSPECTOR',
  'CONTRACTOR',
  'EMPLOYER',
  'RESTRICTED',
];

const _rolePermissions = <String, Set<String>>{
  'COMPANY_ADMIN': {'*'},
  'PROJECT_MANAGER': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.approve,
    Permission.viewFinance,
    Permission.manageContracts,
    Permission.manageProcurement,
    Permission.manageSite,
    Permission.sync,
  },
  'ACCOUNTANT': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.approve,
    Permission.viewFinance,
    Permission.manageFinance,
    Permission.closePeriod,
    Permission.sync,
  },
  'FINANCE_OFFICER': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.viewFinance,
    Permission.manageFinance,
    Permission.approve,
    Permission.sync,
  },
  'PROCUREMENT_OFFICER': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.viewFinance,
    Permission.manageProcurement,
    Permission.sync,
  },
  'WAREHOUSE_MANAGER': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.manageWarehouse,
    Permission.manageProcurement,
    Permission.sync,
  },
  'SITE_SUPERVISOR': {
    Permission.view,
    Permission.create,
    Permission.edit,
    Permission.manageSite,
    Permission.sync,
  },
  'INSPECTOR': {
    Permission.view,
    Permission.inspect,
    Permission.viewFinance,
  },
  'CONTRACTOR': {
    Permission.view,
    Permission.manageSite,
    Permission.sync,
  },
  'EMPLOYER': {
    Permission.view,
    Permission.viewFinance,
    Permission.inspect,
  },
  'RESTRICTED': {Permission.view},
};

class RbacPolicy {
  const RbacPolicy._();

  static bool allows(String role, String permission) {
    final set = _rolePermissions[role];
    if (set == null) return false;
    return set.contains('*') || set.contains(permission);
  }

  static List<String> permissionsFor(String role) =>
      Permission.all.where((p) => allows(role, p)).toList();

  /// Data-layer guard; hiding a button is never sufficient authorization.
  static void require(String role, String permission) {
    if (!allows(role, permission)) {
      throw StateError('دسترسی نقش $role به عملیات $permission مجاز نیست.');
    }
  }
}

class AuthFailure implements Exception {
  const AuthFailure(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}

class AuthenticatedUser {
  const AuthenticatedUser({
    required this.id,
    required this.companyId,
    required this.username,
    required this.displayName,
    required this.role,
    required this.sessionId,
  });

  final int id;
  final int companyId;
  final String username;
  final String displayName;
  final String role;
  final int sessionId;

  bool can(String permission) => RbacPolicy.allows(role, permission);
}

const _maxFailedAttempts = 5;
const _lockMinutes = 15;
const _sessionHours = 12;
const _pbkdf2Iterations = 120000;

Future<Map<String, String>> _hashPassword(String password) async {
  if (password.length < 8) {
    throw ArgumentError('رمز عبور باید حداقل ۸ نویسه باشد.');
  }
  final random = Random.secure();
  final salt = List<int>.generate(16, (_) => random.nextInt(256));
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _pbkdf2Iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: password, nonce: salt);
  return {
    'salt': base64Encode(salt),
    'hash': base64Encode(await key.extractBytes()),
  };
}

Future<bool> _verifyPassword(
    String password, String saltBase64, String hashBase64) async {
  try {
    final salt = base64Decode(saltBase64);
    final expected = base64Decode(hashBase64);
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _pbkdf2Iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    final actual = await key.extractBytes();
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  } catch (_) {
    return false;
  }
}

Future<String> _tokenHash(String token) async {
  final digest = await Sha256().hash(utf8.encode(token));
  return base64Encode(digest.bytes);
}

String _newToken() {
  final random = Random.secure();
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return base64UrlEncode(bytes);
}

extension AppSecurityStore on OfflineStore {
  Future<int> createCompanyUser(
    int companyId, {
    required String username,
    required String displayName,
    required String role,
    required String password,
    String? actorRole,
  }) async {
    if (!appRoles.contains(role)) throw ArgumentError('نقش معتبر نیست.');
    if (username.trim().length < 3)
      throw ArgumentError('نام کاربری کوتاه است.');
    if (displayName.trim().length < 2)
      throw ArgumentError('نام نمایشی الزامی است.');
    if (actorRole != null)
      RbacPolicy.require(actorRole, Permission.manageUsers);
    final hashed = await _hashPassword(password);
    final id = await db.insert('company_users', {
      'company_id': companyId,
      'username': username.trim(),
      'display_name': displayName.trim(),
      'role': role,
      'password_hash': hashed['hash'],
      'salt': hashed['salt'],
    });
    await _audit(
        companyId, null, 'USER_CREATED', 'company_users', id, 'نقش: $role');
    return id;
  }

  Future<String> login(
    int companyId, {
    required String username,
    required String password,
    String? deviceId,
  }) async {
    final rows = await db.query('company_users',
        where: 'company_id=? AND username=?',
        whereArgs: [companyId, username.trim()],
        limit: 1);
    if (rows.isEmpty) {
      await _audit(companyId, null, 'LOGIN_FAILED', 'company_users', null,
          'کاربر ناشناس: ${username.trim()}');
      throw const AuthFailure(
          'invalid_credentials', 'نام کاربری یا رمز نادرست است.');
    }
    final user = rows.single;
    final status = user['status'] as String;
    if (status != 'ACTIVE') {
      throw const AuthFailure('user_disabled', 'حساب کاربری غیرفعال است.');
    }
    final lockedUntil = user['locked_until'] as String?;
    if (lockedUntil != null &&
        DateTime.tryParse(lockedUntil)?.isAfter(DateTime.now()) == true) {
      throw const AuthFailure(
          'user_locked', 'حساب کاربری موقتاً قفل شده است. بعداً تلاش کنید.');
    }
    final hash = user['password_hash'] as String?;
    final salt = user['salt'] as String?;
    final ok = hash != null &&
        salt != null &&
        await _verifyPassword(password, salt, hash);
    if (!ok) {
      final failed = (user['failed_attempts'] as int) + 1;
      final lock = failed >= _maxFailedAttempts
          ? DateTime.now()
              .add(const Duration(minutes: _lockMinutes))
              .toIso8601String()
          : null;
      await db.update(
          'company_users',
          {
            'failed_attempts': failed,
            'locked_until': lock,
          },
          where: 'id=?',
          whereArgs: [user['id']]);
      await _audit(companyId, user['id'] as int, 'LOGIN_FAILED',
          'company_users', user['id'] as int, 'تلاش ناموفق شماره $failed');
      throw const AuthFailure(
          'invalid_credentials', 'نام کاربری یا رمز نادرست است.');
    }
    await db.update(
        'company_users',
        {
          'failed_attempts': 0,
          'locked_until': null,
          'last_login_at': DateTime.now().toIso8601String(),
        },
        where: 'id=?',
        whereArgs: [user['id']]);
    final token = _newToken();
    final sessionId = await db.insert('app_sessions', {
      'user_id': user['id'],
      'token_hash': await _tokenHash(token),
      'device_id': deviceId,
      'expires_at': DateTime.now()
          .add(const Duration(hours: _sessionHours))
          .toIso8601String(),
    });
    await _audit(companyId, user['id'] as int, 'LOGIN_SUCCESS', 'app_sessions',
        sessionId, null);
    return token;
  }

  Future<AuthenticatedUser> authorize(int companyId, String token) async {
    final rows = await db.rawQuery('''
      SELECT u.*, s.id AS session_id, s.expires_at, s.revoked_at
      FROM app_sessions s JOIN company_users u ON u.id=s.user_id
      WHERE s.token_hash=? AND u.company_id=?
      LIMIT 1
    ''', [await _tokenHash(token), companyId]);
    if (rows.isEmpty) {
      throw const AuthFailure('invalid_session', 'نشست معتبر نیست.');
    }
    final row = rows.single;
    if (row['revoked_at'] != null) {
      throw const AuthFailure('session_revoked', 'نشست باطل شده است.');
    }
    final expires = DateTime.tryParse(row['expires_at'] as String);
    if (expires == null || expires.isBefore(DateTime.now())) {
      throw const AuthFailure('session_expired', 'نشست منقضی شده است.');
    }
    if (row['status'] != 'ACTIVE') {
      throw const AuthFailure('user_disabled', 'حساب کاربری غیرفعال است.');
    }
    return AuthenticatedUser(
      id: row['id'] as int,
      companyId: row['company_id'] as int,
      username: row['username'] as String,
      displayName: row['display_name'] as String,
      role: row['role'] as String,
      sessionId: row['session_id'] as int,
    );
  }

  Future<AuthenticatedUser> authorizeWithPermission(
      int companyId, String token, String permission) async {
    final user = await authorize(companyId, token);
    RbacPolicy.require(user.role, permission);
    return user;
  }

  Future<void> logout(int companyId, String token) async {
    final hash = await _tokenHash(token);
    final rows = await db.query('app_sessions',
        columns: ['id', 'user_id'],
        where: 'token_hash=?',
        whereArgs: [hash],
        limit: 1);
    if (rows.isEmpty) return;
    await db.update(
        'app_sessions', {'revoked_at': DateTime.now().toIso8601String()},
        where: 'id=?', whereArgs: [rows.first['id']]);
    await _audit(companyId, rows.first['user_id'] as int, 'LOGOUT',
        'app_sessions', rows.first['id'] as int, null);
  }

  Future<void> revokeAllSessions(int companyId, int userId) async {
    await db.update(
        'app_sessions', {'revoked_at': DateTime.now().toIso8601String()},
        where: 'user_id=? AND revoked_at IS NULL', whereArgs: [userId]);
    await _audit(
        companyId, null, 'SESSIONS_REVOKED', 'company_users', userId, null);
  }

  Future<void> setUserStatus(int companyId, int userId, String status) async {
    if (!const {'ACTIVE', 'SUSPENDED', 'DISABLED'}.contains(status)) {
      throw ArgumentError('وضعیت کاربر معتبر نیست.');
    }
    final count = await db.update('company_users', {'status': status},
        where: 'id=? AND company_id=?', whereArgs: [userId, companyId]);
    if (count != 1) throw StateError('کاربر پیدا نشد.');
    if (status != 'ACTIVE') await revokeAllSessions(companyId, userId);
    await _audit(
        companyId, null, 'USER_STATUS', 'company_users', userId, status);
  }

  Future<List<Map<String, Object?>>> companyUsers(int companyId) =>
      db.query('company_users',
          columns: [
            'id',
            'username',
            'display_name',
            'role',
            'status',
            'failed_attempts',
            'last_login_at'
          ],
          where: 'company_id=?',
          whereArgs: [companyId],
          orderBy: 'display_name');

  Future<void> grantContractAccess(
      int companyId, int userId, int contractId, String permission) async {
    if (!const {'VIEW', 'EDIT', 'APPROVE'}.contains(permission)) {
      throw ArgumentError('مجوز قرارداد معتبر نیست.');
    }
    final scope = await db.rawQuery('''
      SELECT 1 FROM company_users u, contracts c
      WHERE u.id=? AND u.company_id=? AND c.id=? AND c.company_id=?
    ''', [userId, companyId, contractId, companyId]);
    if (scope.isEmpty) throw StateError('کاربر یا قرارداد معتبر نیست.');
    await db.insert(
        'contract_access_grants',
        {
          'company_id': companyId,
          'user_id': userId,
          'contract_id': contractId,
          'permission': permission,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
    await _audit(companyId, userId, 'CONTRACT_GRANT', 'contracts', contractId,
        permission);
  }

  Future<bool> canAccessContract(
      int companyId, int userId, int contractId) async {
    final rows = await db.query('contract_access_grants',
        columns: ['id'],
        where: 'company_id=? AND user_id=? AND contract_id=?',
        whereArgs: [companyId, userId, contractId],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<void> audit({
    required int companyId,
    int? userId,
    required String action,
    String? entityType,
    int? entityId,
    String? detail,
  }) =>
      _audit(companyId, userId, action, entityType, entityId, detail);

  Future<List<Map<String, Object?>>> auditTrail(int companyId,
      {int limit = 200}) {
    return db.query('audit_log',
        where: 'company_id=?',
        whereArgs: [companyId],
        orderBy: 'id DESC',
        limit: limit);
  }

  Future<void> _audit(int companyId, int? userId, String action,
      String? entityType, int? entityId, String? detail) async {
    await db.insert('audit_log', {
      'company_id': companyId,
      'user_id': userId,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'detail': detail,
    });
  }
}
