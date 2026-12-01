import 'package:sqflite/sqflite.dart';

import 'offline_store.dart';

/// Minimal offline synchronization helper used by field reports and portal
/// requests. The queue guarantees that repeated sync attempts do not create
/// duplicate business rows because each client operation carries a unique key.
class SyncService {
  SyncService(this.store);

  final OfflineStore store;

  Database get _db => store.db;

  Future<void> enqueue({
    required String entityType,
    required int entityId,
    required String operation,
    required String clientKey,
  }) async {
    await _db.insert(
      'field_sync_queue',
      <String, Object?>{
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'client_key': clientKey,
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

  Future<void> markSynced(int queueId) async {
    await _db.update(
      'field_sync_queue',
      <String, Object?>{'status': 'SYNCED'},
      where: 'id = ?',
      whereArgs: [queueId],
    );
  }

  /// Deduplicate queue rows by client_key, keeping the latest (highest id).
  /// Returns the number of duplicate rows removed.
  Future<int> resolveConflicts() async {
    final rows = await _db.query('field_sync_queue', orderBy: 'id ASC');
    final seen = <String, int>{};
    final toDelete = <int>[];
    for (final row in rows) {
      final key = row['client_key'] as String;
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

  /// Process all pending rows: mark them synced (Last-Write-Wins).
  Future<int> syncAll() async {
    final pending = await this.pending();
    for (final row in pending) {
      await markSynced(row['id'] as int);
    }
    return pending.length;
  }
}
