import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sqflite/sqflite.dart';

import 'offline_store.dart';

class SyncException implements Exception {
  const SyncException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  @override
  String toString() => 'SyncException($statusCode): $message';
}

class SyncRecord {
  const SyncRecord({
    required this.clientKey,
    required this.entityType,
    required this.entityId,
    required this.operation,
    required this.payload,
    required this.attempts,
    this.serverRevision,
  });

  final String clientKey;
  final String entityType;
  final int entityId;
  final String operation;
  final Map<String, dynamic> payload;
  final int attempts;
  final int? serverRevision;
}

class SyncRunResult {
  const SyncRunResult({
    required this.pushed,
    required this.duplicates,
    required this.conflicts,
    required this.failed,
    required this.pulled,
    required this.applied,
    required this.cursor,
  });

  final int pushed;
  final int duplicates;
  final int conflicts;
  final int failed;
  final int pulled;
  final int applied;
  final int cursor;

  bool get clean => conflicts == 0 && failed == 0;
}

/// Entity types that may be created/updated from the server. Financial
/// documents are append-only: an update or delete arriving from another device
/// is recorded as a conflict instead of silently overwriting history.
const _syncableEntities = <String, ({String table, bool financial})>{
  'customers': (table: 'customers', financial: false),
  'fixed_assets': (table: 'fixed_assets', financial: false),
  'correspondence': (table: 'correspondence', financial: false),
  'expenses': (table: 'expenses', financial: true),
  'payments': (table: 'payments', financial: true),
  'receipts': (table: 'receipts', financial: true),
  'statements': (table: 'statements', financial: true),
  'journal_entries': (table: 'journal_entries', financial: true),
  'insurance_certificates': (table: 'insurance_certificates', financial: true),
  'payroll_runs': (table: 'payroll_runs', financial: true),
  'retention_releases': (table: 'retention_releases', financial: true),
  'final_statements': (table: 'final_statements', financial: true),
  'sales_invoices': (table: 'sales_invoices', financial: true),
  'sales_returns': (table: 'sales_returns', financial: true),
  'customer_receipts': (table: 'customer_receipts', financial: true),
  'asset_depreciation': (table: 'asset_depreciation', financial: true),
};

class SyncEngine {
  SyncEngine(
    this.store, {
    required this.baseUri,
    required this.token,
    required this.companyId,
    required this.deviceId,
    HttpClient? client,
    this.maxAttempts = 5,
  }) : _client = client ?? HttpClient();

  final OfflineStore store;
  final Uri baseUri;
  final String token;
  final int companyId;
  final String deviceId;
  final int maxAttempts;
  final HttpClient _client;

  Database get _db => store.db;

  Future<int> enqueue({
    required String entityType,
    required int entityId,
    required String operation,
    required Map<String, dynamic> payload,
    String? clientKey,
  }) async {
    final key = clientKey?.trim().isNotEmpty == true
        ? clientKey!.trim()
        : '$deviceId-$entityType-$entityId-'
            '${DateTime.now().microsecondsSinceEpoch}';
    await _db.insert(
      'sync_outbox',
      {
        'company_id': companyId,
        'device_id': deviceId,
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'client_key': key,
        'payload_json': jsonEncode(payload),
        'status': 'PENDING',
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    final rows = await _db.query('sync_outbox',
        columns: ['id'], where: 'client_key=?', whereArgs: [key], limit: 1);
    return rows.first['id'] as int;
  }

  Future<List<Map<String, Object?>>> pending({int limit = 100}) {
    return _db.query('sync_outbox',
        where: 'company_id=? AND status IN (?,?,?) AND attempts < ?',
        whereArgs: [companyId, 'PENDING', 'FAILED', 'SENDING', maxAttempts],
        orderBy: 'id ASC',
        limit: limit);
  }

  Future<List<Map<String, Object?>>> outbox({int limit = 200}) =>
      _db.query('sync_outbox',
          where: 'company_id=?',
          whereArgs: [companyId],
          orderBy: 'id DESC',
          limit: limit);

  Future<List<Map<String, Object?>>> openConflicts() =>
      _db.query('sync_conflicts',
          where: "company_id=? AND status='OPEN'",
          whereArgs: [companyId],
          orderBy: 'id DESC');

  Future<void> resolveConflict(int conflictId, String resolution,
      {String? status = 'RESOLVED'}) async {
    await _db.update(
        'sync_conflicts',
        {
          'status': status,
          'resolution': resolution,
          'resolved_at': DateTime.now().toIso8601String(),
        },
        where: 'id=? AND company_id=?',
        whereArgs: [conflictId, companyId]);
  }

  Future<int> _cursor() async {
    final rows = await _db.query('sync_state',
        columns: ['last_cursor'],
        where: 'company_id=? AND device_id=?',
        whereArgs: [companyId, deviceId],
        limit: 1);
    return rows.isEmpty ? 0 : rows.first['last_cursor'] as int;
  }

  Future<void> _saveCursor(int cursor, {bool pushed = false}) async {
    final exists = await _db.query('sync_state',
        columns: ['company_id'],
        where: 'company_id=? AND device_id=?',
        whereArgs: [companyId, deviceId],
        limit: 1);
    final now = DateTime.now().toIso8601String();
    if (exists.isEmpty) {
      await _db.insert('sync_state', {
        'company_id': companyId,
        'device_id': deviceId,
        'last_cursor': cursor,
        'last_pull_at': pushed ? null : now,
        'last_push_at': pushed ? now : null,
      });
    } else {
      await _db.update(
          'sync_state',
          {
            'last_cursor': cursor,
            if (pushed) 'last_push_at': now else 'last_pull_at': now,
          },
          where: 'company_id=? AND device_id=?',
          whereArgs: [companyId, deviceId]);
    }
  }

  Future<Map<String, dynamic>> _request(
      String method, String path, Map<String, dynamic>? body) async {
    final root = baseUri.toString().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$root$path');
    final request =
        await _client.openUrl(method, uri).timeout(const Duration(seconds: 20));
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.contentType = ContentType.json;
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(const Duration(seconds: 30));
    final text = await utf8.decoder.bind(response).join();
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SyncException(
        text.isEmpty ? 'پاسخ نامعتبر سرور' : text,
        statusCode: response.statusCode,
      );
    }
    if (text.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const SyncException('پاسخ سرور JSON معتبر نیست.');
    }
    return decoded;
  }

  /// Push local outbox rows, then pull remote changes after the stored cursor.
  /// A failed network call is recorded per row and retried by the next run.
  Future<SyncRunResult> sync() async {
    var pushed = 0;
    var duplicates = 0;
    var conflicts = 0;
    var failed = 0;
    final rows = await pending();
    if (rows.isNotEmpty) {
      final records = [
        for (final row in rows)
          {
            'client_key': row['client_key'],
            'entity_type': row['entity_type'],
            'entity_id': row['entity_id'],
            'operation': row['operation'],
            'payload': jsonDecode(row['payload_json'] as String),
          }
      ];
      for (final row in rows) {
        await _db.update(
            'sync_outbox',
            {
              'status': 'SENDING',
              'attempts': (row['attempts'] as int) + 1,
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id=?',
            whereArgs: [row['id']]);
      }
      try {
        final response = await _request('POST', '/api/v1/sync/push', {
          'company_id': companyId,
          'device_id': deviceId,
          'records': records,
        });
        final accepted = (response['accepted'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
        final duplicateKeys =
            (response['duplicates'] as List<dynamic>? ?? const [])
                .map((e) => e.toString())
                .toSet();
        final conflictRows =
            (response['conflicts'] as List<dynamic>? ?? const [])
                .cast<Map<String, dynamic>>();
        final now = DateTime.now().toIso8601String();
        for (final item in accepted) {
          await _db.update(
              'sync_outbox',
              {
                'status': 'SYNCED',
                'server_revision': item['revision'],
                'last_error': null,
                'synced_at': now,
                'updated_at': now,
              },
              where: 'client_key=? AND company_id=?',
              whereArgs: [item['client_key'], companyId]);
          pushed++;
        }
        for (final key in duplicateKeys) {
          await _db.update(
              'sync_outbox',
              {
                'status': 'SYNCED',
                'last_error': null,
                'synced_at': now,
                'updated_at': now,
              },
              where: 'client_key=? AND company_id=?',
              whereArgs: [key, companyId]);
          duplicates++;
        }
        for (final item in conflictRows) {
          await _db.update(
              'sync_outbox',
              {
                'status': 'CONFLICT',
                'last_error': item['reason']?.toString(),
                'updated_at': now,
              },
              where: 'client_key=? AND company_id=?',
              whereArgs: [item['client_key'], companyId]);
          await _recordConflict(
            entityType: item['entity_type']?.toString() ?? 'unknown',
            entityId: (item['entity_id'] as num?)?.toInt() ?? 0,
            clientKey: item['client_key']?.toString(),
            localJson: item['client_json']?.toString(),
            serverJson: item['server_json']?.toString(),
            reason: item['reason']?.toString() ?? 'تعارض سرور',
          );
          conflicts++;
        }
        await _saveCursor(await _cursor(), pushed: true);
      } catch (error) {
        final now = DateTime.now().toIso8601String();
        for (final row in rows) {
          await _db.update(
              'sync_outbox',
              {
                'status': 'FAILED',
                'last_error': error.toString(),
                'updated_at': now,
              },
              where: 'id=?',
              whereArgs: [row['id']]);
          failed++;
        }
        rethrow;
      }
    }

    final since = await _cursor();
    final response = await _request(
        'GET',
        '/api/v1/sync/pull?company_id=$companyId&device_id=$deviceId'
            '&since=$since',
        null);
    final pulled = (response['records'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    var applied = 0;
    for (final record in pulled) {
      final didApply = await applyRemoteRecord(record);
      if (didApply) applied++;
    }
    final cursor = (response['cursor'] as num?)?.toInt() ?? since;
    await _saveCursor(cursor);
    return SyncRunResult(
      pushed: pushed,
      duplicates: duplicates,
      conflicts: conflicts,
      failed: failed,
      pulled: pulled.length,
      applied: applied,
      cursor: cursor,
    );
  }

  /// Applies one downloaded record using the documented per-entity policy.
  /// Financial records are never overwritten or deleted; the discrepancy is
  /// stored for explicit user resolution.
  static const _financialScopeSql = <String, String>{
    'expenses':
        'SELECT 1 FROM expenses x JOIN contracts c ON c.id=x.contract_id '
            'WHERE x.id=? AND c.company_id=?',
    'payments':
        'SELECT 1 FROM payments x JOIN contracts c ON c.id=x.contract_id '
            'WHERE x.id=? AND c.company_id=?',
    'receipts':
        'SELECT 1 FROM receipts x JOIN contracts c ON c.id=x.contract_id '
            'WHERE x.id=? AND c.company_id=?',
    'statements':
        'SELECT 1 FROM statements x JOIN contracts c ON c.id=x.contract_id '
            'WHERE x.id=? AND c.company_id=?',
    'retention_releases': 'SELECT 1 FROM retention_releases x '
        'JOIN contract_retentions r ON r.id=x.retention_id '
        'WHERE x.id=? AND r.company_id=?',
    'final_statements': 'SELECT 1 FROM final_statements x '
        'JOIN contracts c ON c.id=x.contract_id '
        'WHERE x.id=? AND c.company_id=?',
    'asset_depreciation': 'SELECT 1 FROM asset_depreciation x '
        'JOIN fixed_assets a ON a.id=x.asset_id '
        'WHERE x.id=? AND a.company_id=?',
  };

  Future<bool> _tableHasCompany(DatabaseExecutor txn, String table) async {
    final columns = await txn.rawQuery('PRAGMA table_info($table)');
    return columns.any((row) => row['name'] == 'company_id');
  }

  Future<Map<String, Object?>?> _localRow(DatabaseExecutor txn,
      String entityType, String table, int entityId) async {
    final hasCompany = await _tableHasCompany(txn, table);
    if (hasCompany) {
      final rows = await txn.query(table,
          where: 'id=? AND company_id=?',
          whereArgs: [entityId, companyId],
          limit: 1);
      return rows.isEmpty ? null : rows.single;
    }
    final rows =
        await txn.query(table, where: 'id=?', whereArgs: [entityId], limit: 1);
    if (rows.isEmpty) return null;
    final scope = _financialScopeSql[entityType];
    if (scope == null) return null;
    final owned = await txn.rawQuery(scope, [entityId, companyId]);
    return owned.isEmpty ? null : rows.single;
  }

  Future<bool> applyRemoteRecord(Map<String, dynamic> record) async {
    final entityType = record['entity_type']?.toString() ?? '';
    final target = _syncableEntities[entityType];
    final entityId = (record['entity_id'] as num?)?.toInt() ?? 0;
    final operation = record['operation']?.toString() ?? 'UPDATE';
    final payloadRaw = record['payload'];
    final payload = payloadRaw is Map<String, dynamic>
        ? payloadRaw
        : payloadRaw is String
            ? (jsonDecode(payloadRaw) as Map).cast<String, dynamic>()
            : <String, dynamic>{};
    if (target == null || entityId <= 0) {
      await _db.transaction((txn) => _recordConflictIn(
            txn,
            entityType: entityType.isEmpty ? 'unknown' : entityType,
            entityId: entityId,
            clientKey: record['client_key']?.toString(),
            localJson: null,
            serverJson: jsonEncode(payload),
            reason: 'نوع موجودیت برای همگام‌سازی پشتیبانی نمی‌شود.',
          ));
      return false;
    }
    return _db.transaction((txn) async {
      final local = await _localRow(txn, entityType, target.table, entityId);
      if (operation == 'CREATE') {
        if (local != null) return false; // duplicate, never overwrite
        final values = Map<String, dynamic>.from(payload)
          ..remove('company_id')
          ..['id'] = entityId;
        if (await _tableHasCompany(txn, target.table)) {
          values['company_id'] = companyId;
        }
        await txn.insert(target.table, values,
            conflictAlgorithm: ConflictAlgorithm.ignore);
        return true;
      }
      if (local == null) {
        await _recordConflictIn(
          txn,
          entityType: entityType,
          entityId: entityId,
          clientKey: record['client_key']?.toString(),
          localJson: null,
          serverJson: jsonEncode(payload),
          reason: 'رکورد محلی برای به‌روزرسانی وجود ندارد.',
        );
        return false;
      }
      if (target.financial) {
        await _recordConflictIn(
          txn,
          entityType: entityType,
          entityId: entityId,
          clientKey: record['client_key']?.toString(),
          localJson: jsonEncode(local),
          serverJson: jsonEncode(payload),
          reason: operation == 'DELETE'
              ? 'حذف رکورد مالی از دستگاه دیگر مجاز نیست.'
              : 'رکورد مالی تغییرپذیر نیست؛ نیازمند بررسی دستی است.',
        );
        return false;
      }
      if (operation == 'DELETE') {
        await txn.delete(target.table,
            where: 'id=? AND company_id=?', whereArgs: [entityId, companyId]);
        return true;
      }
      final values = Map<String, dynamic>.from(payload)
        ..remove('company_id')
        ..remove('id');
      if (values.isEmpty) return false;
      await txn.update(target.table, values,
          where: 'id=? AND company_id=?', whereArgs: [entityId, companyId]);
      return true;
    });
  }

  Future<void> _recordConflict({
    required String entityType,
    required int entityId,
    String? clientKey,
    String? localJson,
    String? serverJson,
    required String reason,
  }) async {
    await _db.transaction((txn) => _recordConflictIn(
          txn,
          entityType: entityType,
          entityId: entityId,
          clientKey: clientKey,
          localJson: localJson,
          serverJson: serverJson,
          reason: reason,
        ));
  }

  Future<void> _recordConflictIn(
    DatabaseExecutor txn, {
    required String entityType,
    required int entityId,
    String? clientKey,
    String? localJson,
    String? serverJson,
    required String reason,
  }) async {
    final duplicate = await txn.query('sync_conflicts',
        columns: ['id'],
        where: "company_id=? AND entity_type=? AND entity_id=? AND "
            "status='OPEN' AND reason=?",
        whereArgs: [companyId, entityType, entityId, reason],
        limit: 1);
    if (duplicate.isNotEmpty) return;
    await txn.insert('sync_conflicts', {
      'company_id': companyId,
      'entity_type': entityType,
      'entity_id': entityId,
      'client_key': clientKey,
      'local_json': localJson,
      'server_json': serverJson,
      'reason': reason,
    });
  }

  void close() => _client.close(force: true);
}
