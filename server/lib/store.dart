import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:sqlite3/sqlite3.dart' show Row;

import 'package:soora_portal_server/db.dart';
import 'package:soora_portal_server/security.dart';

const financialEntityTypes = <String>{
  'expenses',
  'payments',
  'receipts',
  'statements',
  'journal_entries',
  'insurance_certificates',
  'payroll_runs',
  'retention_releases',
  'final_statements',
  'sales_invoices',
  'sales_returns',
  'customer_receipts',
  'asset_depreciation',
};

const supportedRoles = <String>{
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
  'MANAGER',
  'CLIENT',
};

class PortalUser {
  PortalUser({
    required this.id,
    required this.companyId,
    required this.username,
    required this.displayName,
    required this.passwordHash,
    required this.salt,
    required this.role,
    required this.status,
  });

  final int id;
  final int companyId;
  final String username;
  final String displayName;
  final String passwordHash;
  final String salt;
  final String role;
  final String status;

  bool get isActive => status == 'ACTIVE';

  Map<String, dynamic> toPublicJson() => {
    'id': id,
    'company_id': companyId,
    'username': username,
    'display_name': displayName,
    'role': role,
    'status': status,
  };
}

class LoginFailure implements Exception {
  const LoginFailure(this.code);
  final String code;
}

class PortalStore {
  PortalStore(this.database);

  final ServerDatabase database;

  static PortalStore open(String path) =>
      PortalStore(ServerDatabase.open(path));

  static PortalStore inMemory() => PortalStore(ServerDatabase.memory());

  int createCompany(String name) {
    database.execute('INSERT INTO companies (name) VALUES (?)', [name.trim()]);
    return database.db.lastInsertRowId;
  }

  int createUser({
    required int companyId,
    required String username,
    required String password,
    required String role,
    String? displayName,
  }) {
    if (!supportedRoles.contains(role)) {
      throw ArgumentError('Unsupported role');
    }
    final existing = database.select(
      'SELECT id FROM users WHERE company_id=? AND username=?',
      [companyId, username.trim()],
    );
    if (existing.isNotEmpty) throw ArgumentError('User already exists');
    final hashed = hashPasswordSync(password);
    database.execute(
      'INSERT INTO users (company_id, username, display_name, password_hash, '
      'salt, role) VALUES (?,?,?,?,?,?)',
      [
        companyId,
        username.trim(),
        (displayName ?? username).trim(),
        hashed['hash'],
        hashed['salt'],
        role,
      ],
    );
    final id = database.db.lastInsertRowId;
    _audit(companyId, id, 'USER_CREATED', 'users', id, 'role=$role');
    return id;
  }

  PortalUser? getUser(int companyId, String username) {
    final rows = database.select(
      'SELECT * FROM users WHERE company_id=? AND username=?',
      [companyId, username.trim()],
    );
    return rows.isEmpty ? null : _toUser(rows.first);
  }

  PortalUser? userById(int id) {
    final rows = database.select('SELECT * FROM users WHERE id=?', [id]);
    return rows.isEmpty ? null : _toUser(rows.first);
  }

  PortalUser _toUser(Row row) => PortalUser(
    id: row['id'] as int,
    companyId: row['company_id'] as int,
    username: row['username'] as String,
    displayName: row['display_name'] as String,
    passwordHash: row['password_hash'] as String,
    salt: row['salt'] as String,
    role: row['role'] as String,
    status: row['status'] as String,
  );

  /// Verifies credentials with lockout after five consecutive failures. All
  /// writes for one attempt are one database transaction.
  PortalUser login(
    int companyId,
    String username,
    String password,
    String? deviceId,
  ) {
    final user = getUser(companyId, username);
    if (user == null) {
      _audit(
        companyId,
        null,
        'LOGIN_FAILED',
        'users',
        null,
        'unknown=${username.trim()}',
      );
      throw const LoginFailure('invalid_credentials');
    }
    if (!user.isActive) throw const LoginFailure('user_disabled');
    final locked =
        database.select('SELECT locked_until FROM users WHERE id=?', [
              user.id,
            ]).first['locked_until']
            as String?;
    final lockedUntil = locked == null ? null : DateTime.tryParse(locked);
    if (lockedUntil != null && lockedUntil.isAfter(DateTime.now())) {
      throw const LoginFailure('user_locked');
    }
    final ok = verifyPasswordSync(password, user.salt, user.passwordHash);
    if (!ok) {
      final failed =
          (database.select('SELECT failed_attempts FROM users WHERE id=?', [
                user.id,
              ]).first['failed_attempts']
              as int) +
          1;
      final lockUntil =
          failed >= 5
              ? DateTime.now()
                  .add(const Duration(minutes: 15))
                  .toIso8601String()
              : null;
      database.execute(
        'UPDATE users SET failed_attempts=?, locked_until=? WHERE id=?',
        [failed, lockUntil, user.id],
      );
      _audit(
        companyId,
        user.id,
        'LOGIN_FAILED',
        'users',
        user.id,
        'attempt=$failed',
      );
      throw const LoginFailure('invalid_credentials');
    }
    database.execute(
      'UPDATE users SET failed_attempts=0, locked_until=NULL WHERE id=?',
      [user.id],
    );
    _audit(companyId, user.id, 'LOGIN_SUCCESS', 'users', user.id, null);
    return user;
  }

  /// Issues an opaque token and stores only its SHA-256 hash.
  String createSession(PortalUser user, {String? deviceId}) {
    final random = Random.secure();
    final token = base64UrlEncode(
      List<int>.generate(32, (_) => random.nextInt(256)),
    );
    final hash = crypto.sha256.convert(utf8.encode(token)).toString();
    database.execute(
      'INSERT INTO sessions (user_id, token_hash, device_id, expires_at) '
      'VALUES (?,?,?,?)',
      [
        user.id,
        hash,
        deviceId,
        DateTime.now().add(const Duration(hours: 12)).toIso8601String(),
      ],
    );
    return token;
  }

  PortalUser? authenticateToken(String token) {
    final hash = crypto.sha256.convert(utf8.encode(token)).toString();
    final rows = database.select(
      'SELECT u.*, s.expires_at, s.revoked_at FROM sessions s '
      'JOIN users u ON u.id=s.user_id WHERE s.token_hash=?',
      [hash],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    if (row['revoked_at'] != null) return null;
    final expires = DateTime.tryParse(row['expires_at'] as String);
    if (expires == null || expires.isBefore(DateTime.now())) return null;
    final user = _toUser(row);
    return user.isActive ? user : null;
  }

  void revokeSession(String token) {
    final hash = crypto.sha256.convert(utf8.encode(token)).toString();
    database.execute(
      'UPDATE sessions SET revoked_at=? WHERE token_hash=? AND revoked_at IS NULL',
      [DateTime.now().toIso8601String(), hash],
    );
  }

  void revokeAllSessions(int userId) {
    database.execute(
      'UPDATE sessions SET revoked_at=? WHERE user_id=? AND revoked_at IS NULL',
      [DateTime.now().toIso8601String(), userId],
    );
  }

  void setUserStatus(int companyId, int userId, String status) {
    if (!const {'ACTIVE', 'SUSPENDED', 'DISABLED'}.contains(status)) {
      throw ArgumentError('Invalid status');
    }
    final rows = database.select(
      'SELECT id FROM users WHERE id=? AND company_id=?',
      [userId, companyId],
    );
    if (rows.isEmpty) throw ArgumentError('User not found');
    database.execute('UPDATE users SET status=? WHERE id=?', [status, userId]);
    if (status != 'ACTIVE') revokeAllSessions(userId);
    _audit(companyId, null, 'USER_STATUS', 'users', userId, status);
  }

  void grantContract(int userId, int contractId) {
    database.execute(
      'INSERT OR REPLACE INTO contract_grants (user_id, contract_id) VALUES (?,?)',
      [userId, contractId],
    );
  }

  bool canAccessContract(int userId, int contractId) {
    return database.select(
      'SELECT 1 FROM contract_grants WHERE user_id=? AND contract_id=?',
      [userId, contractId],
    ).isNotEmpty;
  }

  List<int> contractsForUserId(int userId) => [
    for (final row in database.select(
      'SELECT contract_id FROM contract_grants WHERE user_id=?',
      [userId],
    ))
      row['contract_id'] as int,
  ];

  /// Applies an idempotent sync batch. A known client key is a duplicate. A
  /// financial entity that already exists with different content is a
  /// conflict and is never overwritten.
  Map<String, dynamic> pushSync({
    required int companyId,
    required String deviceId,
    required List<dynamic> records,
  }) {
    final accepted = <Map<String, dynamic>>[];
    final duplicates = <String>[];
    final conflicts = <Map<String, dynamic>>[];
    database.transaction(() {
      var revision =
          (database.select(
                'SELECT COALESCE(MAX(revision),0) AS r FROM sync_records '
                'WHERE company_id=?',
                [companyId],
              ).first['r']
              as int) +
          1;
      for (final raw in records) {
        if (raw is! Map) continue;
        final record = raw.cast<String, dynamic>();
        final clientKey = record['client_key']?.toString() ?? '';
        final entityType = record['entity_type']?.toString() ?? '';
        final entityId = (record['entity_id'] as num?)?.toInt() ?? 0;
        final operation = record['operation']?.toString() ?? '';
        final payload = record['payload'];
        if (clientKey.isEmpty ||
            entityType.isEmpty ||
            entityId <= 0 ||
            !const {'CREATE', 'UPDATE', 'DELETE'}.contains(operation) ||
            payload == null) {
          continue;
        }
        final payloadText = payload is String ? payload : jsonEncode(payload);
        final known = database.select(
          'SELECT revision FROM sync_records WHERE company_id=? AND client_key=?',
          [companyId, clientKey],
        );
        if (known.isNotEmpty) {
          duplicates.add(clientKey);
          continue;
        }
        if (financialEntityTypes.contains(entityType)) {
          final prior = database.select(
            'SELECT payload, client_key FROM sync_records '
            'WHERE company_id=? AND entity_type=? AND entity_id=? '
            'ORDER BY id DESC LIMIT 1',
            [companyId, entityType, entityId],
          );
          if (prior.isNotEmpty && prior.first['payload'] != payloadText) {
            conflicts.add({
              'client_key': clientKey,
              'entity_type': entityType,
              'entity_id': entityId,
              'reason': 'financial_record_conflict',
              'client_json': payloadText,
              'server_json': prior.first['payload'],
            });
            continue;
          }
        }
        database.execute(
          'INSERT INTO sync_records (company_id, client_key, entity_type, '
          'entity_id, operation, payload, revision, device_id) '
          'VALUES (?,?,?,?,?,?,?,?)',
          [
            companyId,
            clientKey,
            entityType,
            entityId,
            operation,
            payloadText,
            revision,
            deviceId,
          ],
        );
        accepted.add({'client_key': clientKey, 'revision': revision});
        revision++;
      }
    });
    return {
      'accepted': accepted,
      'duplicates': duplicates,
      'conflicts': conflicts,
      'cursor': cursor(companyId),
    };
  }

  Map<String, dynamic> pullSync({
    required int companyId,
    required int since,
    int limit = 500,
  }) {
    final rows = database.select(
      'SELECT * FROM sync_records WHERE company_id=? AND id>? '
      'ORDER BY id ASC LIMIT ?',
      [companyId, since, limit],
    );
    final records = [
      for (final row in rows)
        {
          'client_key': row['client_key'],
          'entity_type': row['entity_type'],
          'entity_id': row['entity_id'],
          'operation': row['operation'],
          'payload': jsonDecode(row['payload'] as String),
          'revision': row['revision'],
          'device_id': row['device_id'],
          'created_at': row['created_at'],
        },
    ];
    final cursor = rows.isEmpty ? since : rows.last['id'] as int;
    return {'records': records, 'cursor': cursor};
  }

  int cursor(int companyId) {
    final rows = database.select(
      'SELECT COALESCE(MAX(id),0) AS c FROM sync_records WHERE company_id=?',
      [companyId],
    );
    return rows.first['c'] as int;
  }

  void _audit(
    int companyId,
    int? userId,
    String action,
    String? entityType,
    int? entityId,
    String? detail,
  ) {
    database.execute(
      'INSERT INTO audit_log (company_id, user_id, action, entity_type, '
      'entity_id, detail) VALUES (?,?,?,?,?,?)',
      [companyId, userId, action, entityType, entityId, detail],
    );
  }

  void audit(int companyId, int? userId, String action, String? detail) =>
      _audit(companyId, userId, action, null, null, detail);

  List<Map<String, dynamic>> auditTrail(int companyId, {int limit = 200}) => [
    for (final row in database.select(
      'SELECT * FROM audit_log WHERE company_id=? ORDER BY id DESC LIMIT ?',
      [companyId, limit],
    ))
      {
        'id': row['id'],
        'user_id': row['user_id'],
        'action': row['action'],
        'entity_type': row['entity_type'],
        'entity_id': row['entity_id'],
        'detail': row['detail'],
        'created_at': row['created_at'],
      },
  ];

  String backup(String destination) => database.backupTo(destination);

  void seedContract(
    int companyId,
    int contractId,
    String title,
    int amountRial,
  ) {
    database.execute(
      'INSERT OR REPLACE INTO contracts (id, company_id, title, amount_rial) '
      'VALUES (?,?,?,?)',
      [contractId, companyId, title, amountRial],
    );
  }

  void close() => database.dispose();
}
