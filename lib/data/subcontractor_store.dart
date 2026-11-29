import '../finance/subcontractor_model.dart';
import 'offline_store.dart';

/// Reads subcontractor exposure for one company/contract. Grouping is done on
/// the existing documented subcontract expenses; no new ledger is written.
extension SubcontractorStore on OfflineStore {
  Future<SubcontractorSnapshot> subcontractors({
    required int companyId,
    required int contractId,
  }) async {
    return db.transaction((txn) async {
      final owner = await txn.query('contracts',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [contractId, companyId],
          limit: 1);
      if (owner.isEmpty) {
        throw StateError('قرارداد در شرکت انتخاب‌شده پیدا نشد.');
      }
      final rows = await txn.rawQuery('''
        SELECT
          COALESCE(
            NULLIF(TRIM(e.counterparty_name),''),
            NULLIF(TRIM(e.detail_title),''),
            'بدون نام مشخص'
          ) AS name,
          COUNT(*) AS expense_count,
          COALESCE(SUM(e.amount_rial),0) AS recognized_rial,
          COALESCE(SUM((
            SELECT COALESCE(SUM(a.amount_rial),0)
            FROM expense_payment_allocations a
            WHERE a.expense_id=e.id
          )),0) AS paid_rial
        FROM expenses e
        JOIN contracts c ON c.id=e.contract_id
        WHERE c.company_id=? AND e.contract_id=? AND e.category_code='subcontract'
        GROUP BY name
        ORDER BY recognized_rial DESC, name
      ''', [companyId, contractId]);
      return SubcontractorSnapshot(
        items: [
          for (final row in rows)
            SubcontractorBalance(
              name: row['name'].toString(),
              expenseCount: row['expense_count'] as int,
              recognizedRial: row['recognized_rial'] as int,
              paidRial: row['paid_rial'] as int,
            ),
        ],
      );
    });
  }
}
