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
}
