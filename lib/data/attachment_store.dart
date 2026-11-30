import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';
import '../finance/attachment_model.dart';
import 'offline_store.dart';

class AttachmentRecord {
  const AttachmentRecord({
    required this.id,
    required this.entity,
    required this.entityId,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    required this.sha256,
    required this.createdAt,
  });
  final int id;
  final AttachmentEntity entity;
  final int entityId;
  final String fileName;
  final String mimeType;
  final int byteSize;
  final String sha256;
  final String createdAt;
}

/// Attachments are contract-scoped and stored as BLOBs inside SQLite.
/// Because `snapshotDatabase()` copies that same file, every attachment is
/// already inside the AES-256-GCM `.svb` backup.
extension AttachmentStore on OfflineStore {
  Future<List<AttachmentRecord>> attachments({
    required int companyId,
    required int contractId,
    required AttachmentEntity entity,
    required int entityId,
  }) async {
    final rows = await db.rawQuery('''
      SELECT a.* FROM document_attachments a
      JOIN contracts c ON c.id = a.contract_id
      WHERE a.company_id=? AND a.contract_id=? AND a.entity_type=?
        AND a.entity_id=? AND c.company_id=?
      ORDER BY a.id DESC
    ''', [companyId, contractId, entity.code, entityId, companyId]);
    return [
      for (final row in rows)
        AttachmentRecord(
          id: row['id'] as int,
          entity: entity,
          entityId: row['entity_id'] as int,
          fileName: row['file_name'].toString(),
          mimeType: row['mime_type'].toString(),
          byteSize: row['byte_size'] as int,
          sha256: row['sha256'].toString(),
          createdAt: row['created_at'].toString(),
        ),
    ];
  }

  Future<int> addAttachment({
    required int companyId,
    required int contractId,
    required AttachmentEntity entity,
    required int entityId,
    required String fileName,
    required String mimeType,
    required Uint8List content,
  }) async {
    final problem = validateAttachment(
      entity: entity,
      fileName: fileName,
      mimeType: mimeType,
      byteLength: content.length,
    );
    if (problem != null) throw ArgumentError(problem);
    final digest = await Sha256().hash(content);
    final sha256 = digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return db.transaction((txn) async {
      await _requireAttachmentEntity(
          txn, companyId, contractId, entity, entityId);
      final duplicate = await txn.query('document_attachments',
          columns: ['id'],
          where: 'contract_id=? AND entity_type=? AND entity_id=? AND sha256=?',
          whereArgs: [contractId, entity.code, entityId, sha256],
          limit: 1);
      if (duplicate.isNotEmpty) {
        throw StateError('این فایل قبلاً به همین سند پیوست شده است.');
      }
      return txn.insert('document_attachments', {
        'company_id': companyId,
        'contract_id': contractId,
        'entity_type': entity.code,
        'entity_id': entityId,
        'file_name': fileName.trim(),
        'mime_type': mimeType.trim(),
        'byte_size': content.length,
        'sha256': sha256,
        'content': content,
      });
    });
  }

  Future<Uint8List> attachmentContent({
    required int companyId,
    required int contractId,
    required int attachmentId,
  }) async {
    final rows = await db.rawQuery('''
      SELECT a.content FROM document_attachments a
      JOIN contracts c ON c.id = a.contract_id
      WHERE a.id=? AND a.contract_id=? AND a.company_id=? AND c.company_id=?
    ''', [attachmentId, contractId, companyId, companyId]);
    if (rows.isEmpty) throw StateError('پیوست در این قرارداد پیدا نشد.');
    final value = rows.single['content'];
    if (value is Uint8List) return value;
    if (value is List<int>) return Uint8List.fromList(value);
    throw StateError('محتوای پیوست خوانده نشد.');
  }

  Future<void> deleteAttachment({
    required int companyId,
    required int contractId,
    required int attachmentId,
  }) async {
    final removed = await db.delete('document_attachments',
        where: 'id=? AND contract_id=? AND company_id=?',
        whereArgs: [attachmentId, contractId, companyId]);
    if (removed != 1) throw StateError('پیوست پیدا نشد یا قبلاً حذف شده است.');
  }

  Future<void> _requireAttachmentEntity(
    DatabaseExecutor txn,
    int companyId,
    int contractId,
    AttachmentEntity entity,
    int entityId,
  ) async {
    final rows = entity == AttachmentEntity.contract
        ? await txn.rawQuery(
            'SELECT 1 FROM contracts WHERE id=? AND company_id=?',
            [entityId, companyId])
        : await txn.rawQuery(
            'SELECT 1 FROM ${entity.table} t JOIN contracts c '
            'ON c.id=t.contract_id WHERE t.id=? AND t.contract_id=? '
            'AND c.company_id=?',
            [entityId, contractId, companyId]);
    if (rows.isEmpty) {
      throw StateError('سند موردنظر برای پیوست در این قرارداد پیدا نشد.');
    }
  }
}
