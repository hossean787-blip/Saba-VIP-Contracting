import '../finance/adjustment_model.dart';
import 'offline_store.dart';

/// Contract-scoped, append-only adjustment ledger. It does not create cash
/// receipts, payments, expenses or statements.
extension ContractAdjustmentStore on OfflineStore {
  Future<ContractAdjustmentLedger> contractAdjustmentLedger({
    required int companyId,
    required int contractId,
  }) async {
    return db.transaction((txn) async {
      final contracts = await txn.query('contracts',
          columns: ['amount_rial'],
          where: 'id=? AND company_id=?',
          whereArgs: [contractId, companyId],
          limit: 1);
      if (contracts.isEmpty) {
        throw StateError('قرارداد در شرکت انتخاب‌شده پیدا نشد.');
      }
      final rows = await txn.query('contract_adjustments',
          where: 'contract_id=?',
          whereArgs: [contractId],
          orderBy: 'adjustment_date DESC, id DESC');
      return ContractAdjustmentLedger(
        originalAmountRial: contracts.single['amount_rial'] as int,
        lines: [
          for (final row in rows)
            ContractAdjustmentLine(
              id: row['id'] as int,
              title: row['title'].toString(),
              date: row['adjustment_date'].toString(),
              basisRef: row['basis_ref'].toString(),
              amountRial: row['amount_rial'] as int,
            ),
        ],
      );
    });
  }

  Future<int> addContractAdjustment({
    required int companyId,
    required int contractId,
    required String title,
    required String date,
    required String basisRef,
    required int amountRial,
  }) async {
    validateAdjustmentEntry(
        title: title, date: date, basisRef: basisRef, amountRial: amountRial);
    return db.transaction((txn) async {
      final contracts = await txn.query('contracts',
          columns: ['amount_rial'],
          where: 'id=? AND company_id=?',
          whereArgs: [contractId, companyId],
          limit: 1);
      if (contracts.isEmpty) {
        throw StateError('قرارداد در شرکت انتخاب‌شده پیدا نشد.');
      }
      final sums = await txn.rawQuery('''
        SELECT COALESCE(SUM(amount_rial),0) AS total
        FROM contract_adjustments WHERE contract_id=?
      ''', [contractId]);
      final nextTotal = checkedAdjustmentTotal([
        sums.single['total'] as int,
        amountRial,
      ]);
      checkedAdjustedAmount(
        originalAmountRial: contracts.single['amount_rial'] as int,
        adjustmentsRial: nextTotal,
      );
      return txn.insert('contract_adjustments', {
        'contract_id': contractId,
        'adjustment_date': date.trim(),
        'title': title.trim(),
        'basis_ref': basisRef.trim(),
        'amount_rial': amountRial,
      });
    });
  }
}
