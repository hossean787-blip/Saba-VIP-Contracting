import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import 'offline_store.dart';
import 'sync_engine.dart';

/// Durable queue helper for field reports and portal records. It never marks an
/// operation as synced on its own: a row becomes SYNCED only after the real
/// HTTP server accepts it (or confirms it was already accepted earlier).
class SyncService {
  SyncService(this.store, {this.engine});

  final OfflineStore store;

  /// Real HTTP sync engine. When it is null (server not configured yet) queued
  /// operations stay untouched and [syncAll] refuses to report success.
  final SyncEngine? engine;

  Database get _db => store.db;

  bool get isConfigured => engine != null;

  Future<void> enqueue({
    required String entityType,
    required int entityId,
    required String operation,
    required String clientKey,
    String? payloadJson,
  }) async {
    await _db.insert(
      'field_sync_queue',
      <String, Object?>{
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'client_key': clientKey,
        'payload_json': payloadJson,
        'status': 'PENDING',
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<Map<String, Object?>>> pending() async {
    return _db.query(
      'field_sync_queue',
      where: "status = ?",
      whereArgs: const ['PENDING'],
      orderBy: 'id ASC',
    );
  }

  /// Rows not confirmed by the server yet (new or failed attempts).
  Future<List<Map<String, Object?>>> awaitingServer() async {
    return _db.query(
      'field_sync_queue',
      where: "status IN ('PENDING','FAILED')",
      orderBy: 'id ASC',
    );
  }

  /// Deduplicate queue rows by client_key, keeping the oldest entry.
  /// Returns the number of duplicate rows removed.
  Future<int> resolveConflicts() async {
    final rows = await _db.query('field_sync_queue', orderBy: 'id ASC');
    final seen = <String, int>{};
    final toDelete = <int>[];
    for (final row in rows) {
      final key = '${row['entity_type']}:${row['client_key']}';
      if (seen.containsKey(key)) {
        toDelete.add(row['id'] as int);
      } else {
        seen[key] = row['id'] as int;
      }
    }
    for (final id in toDelete) {
      await _db.delete('field_sync_queue', where: 'id = ?', whereArgs: [id]);
    }
    return toDelete.length;
  }

  String _outboxKey(Map<String, Object?> row) =>
      'field:${row['entity_type']}:${row['client_key']}';

  Map<String, dynamic> _payload(Object? raw) {
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return decoded.cast<String, dynamic>();
        return <String, dynamic>{'value': decoded};
      } catch (_) {
        return <String, dynamic>{'raw': raw};
      }
    }
    return <String, dynamic>{'queued': true};
  }

  /// Sends every queued operation through the real HTTP engine. Nothing is
  /// marked SYNCED unless the server accepted it or reported its key as a
  /// duplicate. Network or server errors keep the rows FAILED and rethrow, so
  /// the next call retries them without creating duplicate server records.
  Future<SyncRunResult> syncAll() async {
    final engine = this.engine;
    if (engine == null) {
      throw StateError(
          'سرور همگام‌سازی تنظیم نشده است؛ عملیات در صف باقی ماند و همگام‌سازی انجام نشد.');
    }
    final rows = await awaitingServer();
    for (final row in rows) {
      await engine.enqueue(
        entityType: row['entity_type'] as String,
        entityId: row['entity_id'] as int,
        operation: row['operation'] as String,
        payload: _payload(row['payload_json']),
        clientKey: _outboxKey(row),
      );
    }
    try {
      final result = await engine.sync();
      for (final row in rows) {
        await _reconcile(row);
      }
      return result;
    } catch (error) {
      for (final row in rows) {
        final outbox = await _db.query(
          'sync_outbox',
          columns: ['last_error'],
          where: 'client_key=?',
          whereArgs: [_outboxKey(row)],
          limit: 1,
        );
        final message = outbox.isEmpty
            ? error.toString()
            : (outbox.first['last_error'] as String? ?? error.toString());
        await _db.update(
          'field_sync_queue',
          <String, Object?>{
            'status': 'FAILED',
            'attempts': ((row['attempts'] as int?) ?? 0) + 1,
            'last_error': message,
          },
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
      rethrow;
    }
  }

  Future<void> _reconcile(Map<String, Object?> row) async {
    final outbox = await _db.query(
      'sync_outbox',
      columns: ['status', 'attempts', 'last_error'],
      where: 'client_key=?',
      whereArgs: [_outboxKey(row)],
      limit: 1,
    );
    if (outbox.isEmpty) return;
    final status = outbox.first['status'] as String? ?? 'PENDING';
    final attempts = (outbox.first['attempts'] as int?) ?? 0;
    final error = outbox.first['last_error'] as String?;
    if (status == 'SYNCED') {
      final now = DateTime.now().toIso8601String();
      await _db.update(
        'field_sync_queue',
        <String, Object?>{
          'status': 'SYNCED',
          'attempts': attempts,
          'last_error': null,
          'synced_at': now,
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      await _markEntitySynced(row);
      return;
    }
    await _db.update(
      'field_sync_queue',
      <String, Object?>{
        'status': status == 'CONFLICT' ? 'CONFLICT' : 'FAILED',
        'attempts': attempts,
        'last_error': error,
      },
      where: 'id = ?',
      whereArgs: [row['id']],
    );
  }

  Future<void> _markEntitySynced(Map<String, Object?> row) async {
    final type = row['entity_type'] as String?;
    final entityId = row['entity_id'] as int?;
    if (type == null || entityId == null) return;
    if (type == 'field_report') {
      await _db.update('field_reports', {'sync_status': 'SYNCED'},
          where: 'id=?', whereArgs: [entityId]);
    } else if (type == 'field_material_request') {
      await _db.update('field_material_requests', {'sync_status': 'SYNCED'},
          where: 'id=?', whereArgs: [entityId]);
    }
  }
}
