import 'package:sqflite/sqflite.dart';
import '../finance/variation_model.dart';
import 'offline_store.dart';

/// Variation orders are contract-scoped. Only a DRAFT can be decided; an
/// approved variation is locked by SQLite and must be corrected by a new one.
extension VariationStore on OfflineStore {
  Future<VariationSummary> variations({
    required int companyId,
    required int contractId,
  }) async {
    return db.transaction((txn) async {
      await _requireVariationContract(txn, companyId, contractId);
      final rows = await txn.query('contract_variations',
          where: 'contract_id=?',
          whereArgs: [contractId],
          orderBy: 'variation_date DESC, id DESC');
      return VariationSummary(entries: [
        for (final row in rows)
          VariationEntry(
            id: row['id'] as int,
            number: row['variation_no'].toString(),
            date: row['variation_date'].toString(),
            title: row['title'].toString(),
            description: (row['description'] ?? '').toString(),
            amountRial: row['amount_rial'] as int,
            timeImpactDays: row['time_impact_days'] as int,
            status: row['status'].toString(),
            basisRef: row['basis_ref'].toString(),
          ),
      ]);
    });
  }

  Future<int> addVariation({
    required int companyId,
    required int contractId,
    required String number,
    required String date,
    required String title,
    required String description,
    required int amountRial,
    required int timeImpactDays,
    required String basisRef,
  }) async {
    validateVariationDraft(
      number: number,
      date: date,
      title: title,
      description: description,
      amountRial: amountRial,
      timeImpactDays: timeImpactDays,
      basisRef: basisRef,
    );
    return db.transaction((txn) async {
      await _requireVariationContract(txn, companyId, contractId);
      return txn.insert('contract_variations', {
        'contract_id': contractId,
        'variation_no': number.trim(),
        'variation_date': date.trim(),
        'title': title.trim(),
        'description': description.trim().isEmpty ? null : description.trim(),
        'amount_rial': amountRial,
        'time_impact_days': timeImpactDays,
        'basis_ref': basisRef.trim(),
        'status': 'DRAFT',
      });
    });
  }

  Future<void> decideVariation({
    required int companyId,
    required int contractId,
    required int variationId,
    required String status,
  }) async {
    validateVariationDecision(status);
    await db.transaction((txn) async {
      await _requireVariationContract(txn, companyId, contractId);
      final rows = await txn.query('contract_variations',
          columns: ['status'],
          where: 'id=? AND contract_id=?',
          whereArgs: [variationId, contractId],
          limit: 1);
      if (rows.isEmpty) {
        throw StateError('دستورکار در این قرارداد پیدا نشد.');
      }
      if (rows.single['status'] != 'DRAFT') {
        throw StateError('تصمیم این دستورکار قبلاً ثبت شده است.');
      }
      final changed = await txn.rawUpdate(
          "UPDATE contract_variations SET status=?, decided_at=datetime('now') "
          'WHERE id=? AND contract_id=?',
          [status, variationId, contractId]);
      if (changed != 1) {
        throw StateError('ثبت تصمیم دستورکار انجام نشد.');
      }
    });
  }

  Future<void> deleteVariation({
    required int companyId,
    required int contractId,
    required int variationId,
  }) async {
    await db.transaction((txn) async {
      await _requireVariationContract(txn, companyId, contractId);
      final rows = await txn.query('contract_variations',
          columns: ['status'],
          where: 'id=? AND contract_id=?',
          whereArgs: [variationId, contractId],
          limit: 1);
      if (rows.isEmpty) {
        throw StateError('دستورکار در این قرارداد پیدا نشد.');
      }
      if (rows.single['status'] == 'APPROVED') {
        throw StateError('دستورکار تأییدشده قابل حذف نیست.');
      }
      final removed = await txn.delete('contract_variations',
          where: 'id=? AND contract_id=?',
          whereArgs: [variationId, contractId]);
      if (removed != 1) {
        throw StateError('حذف دستورکار انجام نشد.');
      }
    });
  }
}

Future<void> _requireVariationContract(
    Transaction txn, int companyId, int contractId) async {
  final rows = await txn.query('contracts',
      columns: ['id'],
      where: 'id=? AND company_id=?',
      whereArgs: [contractId, companyId],
      limit: 1);
  if (rows.isEmpty) {
    throw StateError('قرارداد در شرکت انتخاب‌شده پیدا نشد.');
  }
}
