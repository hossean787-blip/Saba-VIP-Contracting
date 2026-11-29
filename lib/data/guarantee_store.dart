import 'package:sqflite/sqflite.dart';
import '../finance/guarantee_model.dart';
import 'offline_store.dart';

/// Guarantees are contract-scoped contingent obligations. Their financial terms
/// are immutable; only an ACTIVE guarantee can be released or claimed once.
extension GuaranteeStore on OfflineStore {
  Future<GuaranteeSummary> guarantees({
    required int companyId,
    required int contractId,
  }) async {
    return db.transaction((txn) async {
      await _requireGuaranteeContract(txn, companyId, contractId);
      final rows = await txn.query('contract_guarantees',
          where: 'contract_id=?',
          whereArgs: [contractId],
          orderBy:
              "CASE status WHEN 'ACTIVE' THEN 0 ELSE 1 END, expiry_date, id");
      return GuaranteeSummary(entries: [
        for (final row in rows)
          GuaranteeEntry(
            id: row['id'] as int,
            typeCode: row['kind'].toString(),
            number: row['guarantee_no'].toString(),
            issuer: row['issuer'].toString(),
            amountRial: row['amount_rial'] as int,
            issueDate: row['issue_date'].toString(),
            expiryDate: row['expiry_date'].toString(),
            basisRef: row['basis_ref'].toString(),
            status: row['status'].toString(),
            statusNote: (row['status_note'] ?? '').toString(),
          ),
      ]);
    });
  }

  Future<int> addGuarantee({
    required int companyId,
    required int contractId,
    required String typeCode,
    required String number,
    required String issuer,
    required int amountRial,
    required String issueDate,
    required String expiryDate,
    required String basisRef,
  }) async {
    validateGuaranteeEntry(
      typeCode: typeCode,
      number: number,
      issuer: issuer,
      amountRial: amountRial,
      issueDate: issueDate,
      expiryDate: expiryDate,
      basisRef: basisRef,
    );
    return db.transaction((txn) async {
      await _requireGuaranteeContract(txn, companyId, contractId);
      return txn.insert('contract_guarantees', {
        'contract_id': contractId,
        'kind': typeCode,
        'guarantee_no': number.trim(),
        'issuer': issuer.trim(),
        'amount_rial': amountRial,
        'issue_date': issueDate.trim(),
        'expiry_date': expiryDate.trim(),
        'basis_ref': basisRef.trim(),
        'status': 'ACTIVE',
      });
    });
  }

  Future<void> decideGuarantee({
    required int companyId,
    required int contractId,
    required int guaranteeId,
    required String status,
    required String note,
  }) async {
    validateGuaranteeStatusChange(status, note);
    await db.transaction((txn) async {
      await _requireGuaranteeContract(txn, companyId, contractId);
      final rows = await txn.query('contract_guarantees',
          columns: ['status'],
          where: 'id=? AND contract_id=?',
          whereArgs: [guaranteeId, contractId],
          limit: 1);
      if (rows.isEmpty) {
        throw StateError('ضمانت‌نامه در این قرارداد پیدا نشد.');
      }
      if (rows.single['status'] != 'ACTIVE') {
        throw StateError('وضعیت این ضمانت‌نامه قبلاً نهایی شده است.');
      }
      final changed = await txn.rawUpdate(
          'UPDATE contract_guarantees SET status=?, status_note=?, '
          "decided_at=datetime('now') WHERE id=? AND contract_id=?",
          [status, note.trim(), guaranteeId, contractId]);
      if (changed != 1) {
        throw StateError('ثبت وضعیت ضمانت‌نامه انجام نشد.');
      }
    });
  }
}

Future<void> _requireGuaranteeContract(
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
