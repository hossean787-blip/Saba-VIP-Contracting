import 'package:sqflite/sqflite.dart';

import 'gl_posting.dart';
import 'offline_store.dart';

class InsuranceCalculation {
  const InsuranceCalculation({
    required this.rateCode,
    required this.rateBp,
    required this.baseMode,
    required this.baseRial,
    required this.calculatedRial,
    required this.adjustmentRial,
    required this.totalRial,
    required this.sourceRef,
    required this.effectiveFrom,
    required this.version,
  });

  final String rateCode;
  final int rateBp;
  final String baseMode;
  final int baseRial;
  final int calculatedRial;
  final int adjustmentRial;
  final int totalRial;
  final String sourceRef;
  final String effectiveFrom;
  final int version;
}

class FinalSettlementReport {
  const FinalSettlementReport({
    required this.contractAmountRial,
    required this.variationsRial,
    required this.statementsRial,
    required this.expensesRial,
    required this.paymentsRial,
    required this.receiptsRial,
    required this.retentionsHeldRial,
    required this.insuranceAssessedRial,
    required this.insurancePaidRial,
    required this.unpaidExpensesRial,
    required this.balanceRial,
    required this.openRetentions,
    required this.clearanceStatus,
    required this.canClose,
  });

  final int contractAmountRial;
  final int variationsRial;
  final int statementsRial;
  final int expensesRial;
  final int paymentsRial;
  final int receiptsRial;
  final int retentionsHeldRial;
  final int insuranceAssessedRial;
  final int insurancePaidRial;
  final int unpaidExpensesRial;
  final int balanceRial;
  final int openRetentions;
  final String clearanceStatus;
  final bool canClose;
}

/// Insurance, clearance, closeout, payroll and HSE workflow.
extension ContractingV15Store on OfflineStore {
  Future<void> _assertContractScope(int companyId, int contractId) async {
    final rows = await db.query('contracts',
        columns: ['id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId],
        limit: 1);
    if (rows.isEmpty) {
      throw StateError('قرارداد در این شرکت پیدا نشد.');
    }
  }

  Future<Map<String, Object?>?> insuranceProfile(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    final rows = await db.query('insurance_profiles',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> saveInsuranceProfile(
    int companyId,
    int contractId, {
    String? caseNo,
    String? workshopCode,
    String? branchName,
    String? contractType,
    String? executionCategory,
    String insuranceStatus = 'DRAFT',
    String? responsibleName,
    int employerMaterialsRial = 0,
    String? notes,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (employerMaterialsRial < 0) {
      throw ArgumentError('مبلغ مصالح کارفرما معتبر نیست.');
    }
    const statuses = {'DRAFT', 'ACTIVE', 'SUSPENDED', 'CLOSED'};
    if (!statuses.contains(insuranceStatus)) {
      throw ArgumentError('وضعیت بیمه معتبر نیست.');
    }
    final values = <String, Object?>{
      'company_id': companyId,
      'contract_id': contractId,
      'case_no': caseNo?.trim(),
      'workshop_code': workshopCode?.trim(),
      'branch_name': branchName?.trim(),
      'contract_type': contractType?.trim(),
      'execution_category': executionCategory?.trim(),
      'insurance_status': insuranceStatus,
      'responsible_name': responsibleName?.trim(),
      'employer_materials_rial': employerMaterialsRial,
      'notes': notes?.trim(),
      'updated_at': DateTime.now().toIso8601String(),
    };
    final existing = await db.query('insurance_profiles',
        columns: ['id'],
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        limit: 1);
    if (existing.isEmpty) {
      return db.insert('insurance_profiles', values);
    }
    final id = existing.first['id'] as int;
    final count = await db.update('insurance_profiles', values,
        where: 'id=? AND company_id=?', whereArgs: [id, companyId]);
    if (count != 1) throw StateError('پرونده بیمه به‌روزرسانی نشد.');
    return id;
  }

  Future<int> addInsuranceRate(
    int companyId, {
    required String code,
    required String title,
    required int rateBp,
    required String baseMode,
    required String effectiveFrom,
    required String sourceRef,
    String? effectiveTo,
    int version = 1,
    String? notes,
  }) async {
    if (code.trim().length < 2) throw ArgumentError('کد نرخ بیمه الزامی است.');
    if (title.trim().length < 2)
      throw ArgumentError('عنوان نرخ بیمه الزامی است.');
    if (rateBp < 0 || rateBp > 10000) {
      throw ArgumentError('نرخ بیمه باید بین ۰ و ۱۰۰۰۰ واحد پایه باشد.');
    }
    const modes = {'GROSS', 'GROSS_MINUS_MATERIALS', 'LABOR'};
    if (!modes.contains(baseMode)) {
      throw ArgumentError('مبنای محاسبه بیمه معتبر نیست.');
    }
    if (!_isDate(effectiveFrom)) {
      throw ArgumentError('تاریخ اجرای نرخ بیمه معتبر نیست.');
    }
    if (effectiveTo != null && !_isDate(effectiveTo)) {
      throw ArgumentError('تاریخ پایان اعتبار نرخ بیمه معتبر نیست.');
    }
    if (effectiveTo != null && effectiveTo.compareTo(effectiveFrom) < 0) {
      throw ArgumentError('پایان اعتبار نرخ قبل از شروع آن است.');
    }
    if (sourceRef.trim().length < 3) {
      throw ArgumentError('منبع قانونی نرخ بیمه الزامی است.');
    }
    try {
      return await db.insert('insurance_rates', {
        'company_id': companyId,
        'code': code.trim(),
        'title': title.trim(),
        'rate_bp': rateBp,
        'base_mode': baseMode,
        'effective_from': effectiveFrom,
        'effective_to': effectiveTo,
        'source_ref': sourceRef.trim(),
        'version': version,
        'notes': notes?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('این نسخه از نرخ بیمه قبلاً ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> insuranceRates(int companyId,
      {String code = ''}) async {
    return db.query('insurance_rates',
        where: 'company_id=? AND (?=\'\' OR code=?)',
        whereArgs: [companyId, code.trim(), code.trim()],
        orderBy: 'code, effective_from DESC, version DESC');
  }

  /// Fails closed when no rate with a valid source/effective date applies.
  Future<InsuranceCalculation> calculateInsurance(
    int companyId,
    int contractId, {
    required String rateCode,
    required String asOfDate,
    required int grossWorkRial,
    int materialsRial = 0,
    int laborRial = 0,
    int manualAdjustmentRial = 0,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (!_isDate(asOfDate)) throw ArgumentError('تاریخ محاسبه معتبر نیست.');
    if (grossWorkRial < 0 || materialsRial < 0 || laborRial < 0) {
      throw ArgumentError('مبالغ محاسبه بیمه معتبر نیستند.');
    }
    final rows = await db.rawQuery('''
      SELECT * FROM insurance_rates
      WHERE company_id=? AND code=? AND effective_from<=?
        AND (effective_to IS NULL OR effective_to>=?)
      ORDER BY effective_from DESC, version DESC LIMIT 1
    ''', [companyId, rateCode.trim(), asOfDate, asOfDate]);
    if (rows.isEmpty) {
      throw StateError(
          'نرخ بیمه معتبر با منبع و تاریخ اجرا برای این تاریخ ثبت نشده است.');
    }
    final rate = rows.first;
    final mode = rate['base_mode'] as String;
    final base = switch (mode) {
      'GROSS_MINUS_MATERIALS' =>
        (grossWorkRial - materialsRial).clamp(0, 1 << 62),
      'LABOR' => laborRial,
      _ => grossWorkRial,
    };
    final rateBp = rate['rate_bp'] as int;
    final calculated = (base * rateBp + 5000) ~/ 10000;
    final total = calculated + manualAdjustmentRial;
    if (total < 0) throw ArgumentError('نتیجه محاسبه بیمه منفی است.');
    return InsuranceCalculation(
      rateCode: rate['code'] as String,
      rateBp: rateBp,
      baseMode: mode,
      baseRial: base,
      calculatedRial: calculated,
      adjustmentRial: manualAdjustmentRial,
      totalRial: total,
      sourceRef: rate['source_ref'] as String,
      effectiveFrom: rate['effective_from'] as String,
      version: rate['version'] as int,
    );
  }

  Future<int> addInsurancePersonnel(
    int companyId,
    int contractId, {
    required String fullName,
    String? nationalId,
    String? insuranceNo,
    String? jobTitle,
    int monthlyWageRial = 0,
    int workDays = 0,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (fullName.trim().length < 2)
      throw ArgumentError('نام کارگر الزامی است.');
    if (monthlyWageRial < 0) throw ArgumentError('دستمزد معتبر نیست.');
    if (workDays < 0 || workDays > 31)
      throw ArgumentError('روز کارکرد معتبر نیست.');
    return db.insert('insurance_personnel', {
      'company_id': companyId,
      'contract_id': contractId,
      'full_name': fullName.trim(),
      'national_id': nationalId?.trim(),
      'insurance_no': insuranceNo?.trim(),
      'job_title': jobTitle?.trim(),
      'monthly_wage_rial': monthlyWageRial,
      'work_days': workDays,
    });
  }

  Future<List<Map<String, Object?>>> insurancePersonnel(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('insurance_personnel',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<int> createClearanceRequest(
    int companyId,
    int contractId, {
    required String requestNo,
    required String requestDate,
    String? trackingNo,
    String? branchName,
    String? responsibleName,
    String? dueDate,
    String? notes,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (requestNo.trim().isEmpty)
      throw ArgumentError('شماره درخواست الزامی است.');
    if (!_isDate(requestDate)) throw ArgumentError('تاریخ درخواست معتبر نیست.');
    if (dueDate != null && !_isDate(dueDate)) {
      throw ArgumentError('مهلت پیگیری معتبر نیست.');
    }
    try {
      return await db.transaction((txn) async {
        final id = await txn.insert('insurance_clearance_requests', {
          'company_id': companyId,
          'contract_id': contractId,
          'request_no': requestNo.trim(),
          'request_date': requestDate,
          'tracking_no': trackingNo?.trim(),
          'branch_name': branchName?.trim(),
          'responsible_name': responsibleName?.trim(),
          'due_date': dueDate,
          'notes': notes?.trim(),
        });
        await txn.insert('insurance_clearance_events', {
          'request_id': id,
          'event_date': requestDate,
          'from_status': null,
          'to_status': 'DRAFT',
          'note': 'ایجاد درخواست',
          'actor': responsibleName?.trim(),
        });
        return id;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره درخواست مفاصاحساب تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> transitionClearanceRequest(
    int companyId,
    int requestId, {
    required String toStatus,
    required String eventDate,
    String? note,
    String? actor,
  }) async {
    const statuses = {
      'DRAFT',
      'READY',
      'SUBMITTED',
      'UNDER_REVIEW',
      'DOCUMENT_REQUIRED',
      'DEBT_ANNOUNCED',
      'OBJECTED',
      'APPROVED',
      'CERTIFICATE_ISSUED',
      'CLOSED'
    };
    if (!statuses.contains(toStatus)) {
      throw ArgumentError('وضعیت درخواست معتبر نیست.');
    }
    if (!_isDate(eventDate)) throw ArgumentError('تاریخ رویداد معتبر نیست.');
    await db.transaction((txn) async {
      final rows = await txn.query('insurance_clearance_requests',
          columns: ['id', 'status'],
          where: 'id=? AND company_id=?',
          whereArgs: [requestId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('درخواست مفاصاحساب پیدا نشد.');
      final from = rows.first['status'] as String;
      if (from == 'CLOSED') {
        throw StateError('درخواست بسته‌شده قابل تغییر نیست.');
      }
      await txn.update('insurance_clearance_requests',
          {'status': toStatus, 'updated_at': DateTime.now().toIso8601String()},
          where: 'id=? AND company_id=?', whereArgs: [requestId, companyId]);
      await txn.insert('insurance_clearance_events', {
        'request_id': requestId,
        'event_date': eventDate,
        'from_status': from,
        'to_status': toStatus,
        'note': note?.trim(),
        'actor': actor?.trim(),
      });
    });
  }

  Future<List<Map<String, Object?>>> clearanceRequests(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('insurance_clearance_requests',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<List<Map<String, Object?>>> clearanceEvents(int requestId) async {
    return db.query('insurance_clearance_events',
        where: 'request_id=?', whereArgs: [requestId], orderBy: 'id ASC');
  }

  Future<int> registerInsuranceCertificate(
    int companyId,
    int contractId, {
    required String certificateNo,
    required String issueDate,
    int? requestId,
    String? validUntil,
    int baseRial = 0,
    int debtRial = 0,
    int paidRial = 0,
    String? receiptNo,
    String? branchName,
    String? fileSha256,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (certificateNo.trim().isEmpty) {
      throw ArgumentError('شماره مفاصاحساب الزامی است.');
    }
    if (!_isDate(issueDate)) throw ArgumentError('تاریخ صدور معتبر نیست.');
    if (validUntil != null && !_isDate(validUntil)) {
      throw ArgumentError('تاریخ اعتبار معتبر نیست.');
    }
    if (baseRial < 0 || debtRial < 0 || paidRial < 0) {
      throw ArgumentError('مبالغ مفاصاحساب معتبر نیستند.');
    }
    if (fileSha256 != null && fileSha256.length != 64) {
      throw ArgumentError('شناسه فایل مفاصاحساب معتبر نیست.');
    }
    try {
      return await db.transaction((txn) async {
        final id = await txn.insert('insurance_certificates', {
          'company_id': companyId,
          'contract_id': contractId,
          'request_id': requestId,
          'certificate_no': certificateNo.trim(),
          'issue_date': issueDate,
          'valid_until': validUntil,
          'base_rial': baseRial,
          'debt_rial': debtRial,
          'paid_rial': paidRial,
          'receipt_no': receiptNo?.trim(),
          'branch_name': branchName?.trim(),
          'file_sha256': fileSha256,
        });
        if (requestId != null) {
          await txn.update(
              'insurance_clearance_requests',
              {
                'status': 'CERTIFICATE_ISSUED',
                'assessed_rial': debtRial,
                'paid_rial': paidRial,
                'updated_at': DateTime.now().toIso8601String(),
              },
              where: 'id=? AND company_id=?',
              whereArgs: [requestId, companyId]);
        }
        return id;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره مفاصاحساب تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> verifyInsuranceCertificate(
      int companyId, int certificateId, String status) async {
    const allow = {'UNVERIFIED', 'VERIFIED', 'REJECTED'};
    if (!allow.contains(status)) throw ArgumentError('وضعیت تأیید معتبر نیست.');
    await db.transaction((txn) async {
      final count = await txn.update(
          'insurance_certificates', {'verification_status': status},
          where: 'id=? AND company_id=?',
          whereArgs: [certificateId, companyId]);
      if (count != 1) throw StateError('مفاصاحساب پیدا نشد.');
      final existing = await txn.query('journal_entries',
          columns: ['id'],
          where: 'company_id=? AND idempotency_key=?',
          whereArgs: [companyId, 'INS-CERT-$certificateId'],
          limit: 1);
      if (status == 'VERIFIED') {
        await GlPoster.postInsuranceCertificate(txn,
            companyId: companyId, certificateId: certificateId);
      } else if (existing.isNotEmpty) {
        await GlPoster.reverse(
          txn,
          companyId: companyId,
          entryId: existing.first['id'] as int,
          entryDate: DateTime.now().toIso8601String().substring(0, 10),
          reason: 'ابطال تأیید مفاصاحساب',
        );
      }
    });
  }

  Future<List<Map<String, Object?>>> insuranceCertificates(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('insurance_certificates',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<int> saveCloseoutStage(
    int companyId,
    int contractId, {
    required String stage,
    String? stageDate,
    String? responsibleName,
    String status = 'PENDING',
    String? notes,
    String? approvedBy,
  }) async {
    await _assertContractScope(companyId, contractId);
    const stages = {
      'PHYSICAL_COMPLETION',
      'INITIAL_INSPECTION',
      'TEMPORARY_HANDOVER',
      'DEFECTS_IDENTIFIED',
      'DEFECTS_CORRECTED',
      'WARRANTY_PERIOD',
      'FINAL_INSPECTION',
      'PERMANENT_HANDOVER',
      'FINAL_CLOSURE'
    };
    const statuses = {'PENDING', 'IN_PROGRESS', 'DONE', 'REJECTED'};
    if (!stages.contains(stage)) throw ArgumentError('مرحله تحویل معتبر نیست.');
    if (!statuses.contains(status))
      throw ArgumentError('وضعیت مرحله معتبر نیست.');
    if (stageDate != null && !_isDate(stageDate)) {
      throw ArgumentError('تاریخ مرحله معتبر نیست.');
    }
    final values = <String, Object?>{
      'company_id': companyId,
      'contract_id': contractId,
      'stage': stage,
      'stage_date': stageDate,
      'responsible_name': responsibleName?.trim(),
      'status': status,
      'notes': notes?.trim(),
      'approved_by': approvedBy?.trim(),
      'approved_at': status == 'DONE' ? DateTime.now().toIso8601String() : null,
    };
    final existing = await db.query('contract_closeout_stages',
        columns: ['id'],
        where: 'contract_id=? AND stage=?',
        whereArgs: [contractId, stage],
        limit: 1);
    if (existing.isEmpty) return db.insert('contract_closeout_stages', values);
    final id = existing.first['id'] as int;
    await db.update('contract_closeout_stages', values,
        where: 'id=? AND company_id=?', whereArgs: [id, companyId]);
    return id;
  }

  Future<List<Map<String, Object?>>> closeoutStages(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('contract_closeout_stages',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id ASC');
  }

  Future<int> createFinalStatement(
    int companyId,
    int contractId, {
    required String statementNo,
    required String statementDate,
    required int grossRial,
    int previousStatementsRial = 0,
    int variationsRial = 0,
    int deductionsRial = 0,
    String? notes,
    List<Map<String, Object?>> lines = const [],
  }) async {
    await _assertContractScope(companyId, contractId);
    if (statementNo.trim().isEmpty)
      throw ArgumentError('شماره صورت‌وضعیت الزامی است.');
    if (!_isDate(statementDate))
      throw ArgumentError('تاریخ صورت‌وضعیت معتبر نیست.');
    if (grossRial < 0 || previousStatementsRial < 0 || deductionsRial < 0) {
      throw ArgumentError('مبالغ صورت‌وضعیت معتبر نیستند.');
    }
    final net = grossRial + variationsRial - deductionsRial;
    try {
      return await db.transaction((txn) async {
        final id = await txn.insert('final_statements', {
          'company_id': companyId,
          'contract_id': contractId,
          'statement_no': statementNo.trim(),
          'statement_date': statementDate,
          'gross_rial': grossRial,
          'previous_statements_rial': previousStatementsRial,
          'variations_rial': variationsRial,
          'deductions_rial': deductionsRial,
          'net_payable_rial': net,
          'notes': notes?.trim(),
        });
        for (final line in lines) {
          final title = (line['title'] as String?)?.trim();
          final kind = line['kind'] as String?;
          final amount = line['amount_rial'] as int?;
          if (title == null ||
              title.length < 2 ||
              !const {'WORK', 'VARIATION', 'DEDUCTION', 'CLAIM'}
                  .contains(kind) ||
              amount == null ||
              amount < 0) {
            throw ArgumentError('ردیف صورت‌وضعیت معتبر نیست.');
          }
          await txn.insert('final_statement_lines', {
            'statement_id': id,
            'title': title,
            'kind': kind,
            'amount_rial': amount,
          });
        }
        return id;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره صورت‌وضعیت قطعی تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> approveFinalStatement(
      int companyId, int statementId, String approvedBy) async {
    if (approvedBy.trim().isEmpty)
      throw ArgumentError('تأییدکننده الزامی است.');
    await db.transaction((txn) async {
      final count = await txn.update(
          'final_statements',
          {
            'status': 'APPROVED',
            'approved_by': approvedBy.trim(),
            'approved_at': DateTime.now().toIso8601String(),
          },
          where: 'id=? AND company_id=? AND status=?',
          whereArgs: [statementId, companyId, 'DRAFT']);
      if (count != 1) throw StateError('صورت‌وضعیت قابل تأیید نیست.');
      await GlPoster.postFinalStatement(txn,
          companyId: companyId, statementId: statementId);
    });
  }

  Future<List<Map<String, Object?>>> finalStatements(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('final_statements',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<int> addRetention(
    int companyId,
    int contractId, {
    required String kind,
    required String title,
    required int originalRial,
    required int retainedRial,
    String? releaseCondition,
    String? expectedReleaseDate,
  }) async {
    await _assertContractScope(companyId, contractId);
    const kinds = {
      'SOCIAL_SECURITY',
      'GOOD_PERFORMANCE',
      'CONTRACTUAL',
      'BANK_GUARANTEE',
      'OTHER'
    };
    if (!kinds.contains(kind)) throw ArgumentError('نوع سپرده معتبر نیست.');
    if (title.trim().length < 2) throw ArgumentError('عنوان سپرده الزامی است.');
    if (originalRial < 0 || retainedRial < 0 || retainedRial > originalRial) {
      throw ArgumentError('مبالغ سپرده معتبر نیستند.');
    }
    if (expectedReleaseDate != null && !_isDate(expectedReleaseDate)) {
      throw ArgumentError('تاریخ آزادسازی معتبر نیست.');
    }
    return db.insert('contract_retentions', {
      'company_id': companyId,
      'contract_id': contractId,
      'kind': kind,
      'title': title.trim(),
      'original_rial': originalRial,
      'retained_rial': retainedRial,
      'release_condition': releaseCondition?.trim(),
      'expected_release_date': expectedReleaseDate,
    });
  }

  Future<void> releaseRetention(
    int companyId,
    int retentionId, {
    required String releaseDate,
    required int amountRial,
    String? reason,
    String? approvedBy,
  }) async {
    if (!_isDate(releaseDate))
      throw ArgumentError('تاریخ آزادسازی معتبر نیست.');
    if (amountRial <= 0) throw ArgumentError('مبلغ آزادسازی معتبر نیست.');
    await db.transaction((txn) async {
      final rows = await txn.query('contract_retentions',
          where: 'id=? AND company_id=?', whereArgs: [retentionId, companyId]);
      if (rows.isEmpty) throw StateError('سپرده پیدا نشد.');
      final row = rows.first;
      final kind = row['kind'] as String;
      final contractId = row['contract_id'] as int;
      final remaining =
          (row['retained_rial'] as int) - (row['released_rial'] as int);
      if (amountRial > remaining) {
        throw ArgumentError('مبلغ آزادسازی از مانده سپرده بیشتر است.');
      }
      if (kind == 'SOCIAL_SECURITY') {
        final cert = await txn.rawQuery('''
          SELECT 1 FROM insurance_certificates
          WHERE company_id=? AND contract_id=? AND verification_status='VERIFIED'
          LIMIT 1
        ''', [companyId, contractId]);
        if (cert.isEmpty) {
          throw StateError(
              'آزادسازی سپرده بیمه نیازمند مفاصاحساب تأییدشده است.');
        }
      }
      if (kind == 'GOOD_PERFORMANCE') {
        final handover = await txn.query('contract_closeout_stages',
            columns: ['id'],
            where:
                "contract_id=? AND stage='PERMANENT_HANDOVER' AND status='DONE'",
            whereArgs: [contractId],
            limit: 1);
        if (handover.isEmpty) {
          throw StateError(
              'آزادسازی حسن انجام کار نیازمند تحویل قطعی تأییدشده است.');
        }
      }
      final releaseId = await txn.insert('retention_releases', {
        'retention_id': retentionId,
        'release_date': releaseDate,
        'amount_rial': amountRial,
        'reason': reason?.trim(),
        'approved_by': approvedBy?.trim(),
      });
      // The operational release and its cash entry commit together.
      await GlPoster.postRetentionRelease(txn,
          companyId: companyId, releaseId: releaseId);
      final released = (row['released_rial'] as int) + amountRial;
      final status = released >= (row['retained_rial'] as int)
          ? 'RELEASED'
          : 'PARTIALLY_RELEASED';
      await txn.update(
          'contract_retentions',
          {
            'released_rial': released,
            'status': status,
            'actual_release_date': status == 'RELEASED' ? releaseDate : null,
            'approval_ref': approvedBy?.trim(),
          },
          where: 'id=? AND company_id=?',
          whereArgs: [retentionId, companyId]);
    });
  }

  Future<List<Map<String, Object?>>> retentions(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('contract_retentions',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<FinalSettlementReport> finalSettlementReport(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    final contractRows = await db.query('contracts',
        columns: ['amount_rial'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    final variations = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS total FROM contract_variations
      WHERE contract_id=? AND status='APPROVED'
    ''', [contractId]);
    final statements = await db.rawQuery('''
      SELECT COALESCE(SUM(gross_rial),0) AS total FROM statements
      WHERE contract_id=? AND status='APPROVED'
    ''', [contractId]);
    final expenses = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS total FROM expenses
      WHERE contract_id=?
    ''', [contractId]);
    final payments = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS total FROM payments
      WHERE contract_id=?
    ''', [contractId]);
    final receipts = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS total FROM receipts
      WHERE contract_id=?
    ''', [contractId]);
    final retentions = await db.rawQuery('''
      SELECT COALESCE(SUM(retained_rial - released_rial),0) AS held,
        COALESCE(SUM(CASE WHEN status IN ('HELD','PARTIALLY_RELEASED')
          THEN 1 ELSE 0 END),0) AS open_count
      FROM contract_retentions WHERE company_id=? AND contract_id=?
    ''', [companyId, contractId]);
    final insurance = await db.rawQuery('''
      SELECT COALESCE(SUM(assessed_rial),0) AS assessed,
        COALESCE(SUM(paid_rial),0) AS paid
      FROM insurance_clearance_requests
      WHERE company_id=? AND contract_id=?
    ''', [companyId, contractId]);
    final unpaid = await db.rawQuery('''
      SELECT COALESCE(SUM(e.amount_rial - COALESCE((
        SELECT SUM(a.amount_rial) FROM expense_payment_allocations a
        WHERE a.expense_id=e.id),0)),0) AS total
      FROM expenses e WHERE e.contract_id=?
    ''', [contractId]);
    final clearance = await db.query('insurance_clearance_requests',
        columns: ['status'],
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC',
        limit: 1);
    final clearanceStatus =
        clearance.isEmpty ? 'NONE' : clearance.first['status'] as String;
    final openRetentions = retentions.first['open_count'] as int;
    final contractAmount = contractRows.first['amount_rial'] as int;
    final statementTotal = statements.first['total'] as int;
    final expenseTotal = expenses.first['total'] as int;
    final paymentTotal = payments.first['total'] as int;
    final receiptTotal = receipts.first['total'] as int;
    final balance = contractAmount +
        (variations.first['total'] as int) -
        statementTotal -
        paymentTotal +
        receiptTotal -
        (retentions.first['held'] as int);
    final canClose = openRetentions == 0 &&
        (unpaid.first['total'] as int) == 0 &&
        (clearanceStatus == 'CERTIFICATE_ISSUED' ||
            clearanceStatus == 'CLOSED');
    return FinalSettlementReport(
      contractAmountRial: contractAmount,
      variationsRial: variations.first['total'] as int,
      statementsRial: statementTotal,
      expensesRial: expenseTotal,
      paymentsRial: paymentTotal,
      receiptsRial: receiptTotal,
      retentionsHeldRial: retentions.first['held'] as int,
      insuranceAssessedRial: insurance.first['assessed'] as int,
      insurancePaidRial: insurance.first['paid'] as int,
      unpaidExpensesRial: unpaid.first['total'] as int,
      balanceRial: balance,
      openRetentions: openRetentions,
      clearanceStatus: clearanceStatus,
      canClose: canClose,
    );
  }

  Future<int> addEmployee(
    int companyId, {
    required String fullName,
    String? nationalId,
    String? insuranceNo,
    String? jobTitle,
    String? department,
    String? hireDate,
    int baseSalaryRial = 0,
  }) async {
    if (fullName.trim().length < 2)
      throw ArgumentError('نام کارمند الزامی است.');
    if (baseSalaryRial < 0) throw ArgumentError('حقوق پایه معتبر نیست.');
    if (hireDate != null && !_isDate(hireDate)) {
      throw ArgumentError('تاریخ استخدام معتبر نیست.');
    }
    try {
      return await db.insert('employees', {
        'company_id': companyId,
        'full_name': fullName.trim(),
        'national_id': nationalId?.trim(),
        'insurance_no': insuranceNo?.trim(),
        'job_title': jobTitle?.trim(),
        'department': department?.trim(),
        'hire_date': hireDate,
        'base_salary_rial': baseSalaryRial,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('کد ملی کارمند تکراری است.');
      }
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> employees(int companyId) async {
    return db.query('employees',
        where: 'company_id=?', whereArgs: [companyId], orderBy: 'full_name');
  }

  Future<int> createPayrollRun(
    int companyId,
    String period,
    List<Map<String, Object?>> lines, {
    String? approvedBy,
  }) async {
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(period)) {
      throw ArgumentError('دوره حقوق معتبر نیست (YYYY-MM).');
    }
    if (lines.isEmpty) throw ArgumentError('ردیف حقوق خالی است.');
    var totalGross = 0;
    var totalDeductions = 0;
    var totalNet = 0;
    for (final line in lines) {
      final gross = line['gross_rial'] as int? ?? 0;
      final insurance = line['insurance_employee_rial'] as int? ?? 0;
      final tax = line['tax_rial'] as int? ?? 0;
      final other = line['other_deductions_rial'] as int? ?? 0;
      if (gross < 0 || insurance < 0 || tax < 0 || other < 0) {
        throw ArgumentError('مبالغ حقوق معتبر نیستند.');
      }
      final net = gross - insurance - tax - other;
      if (net < 0) throw ArgumentError('خالص حقوق منفی است.');
      totalGross += gross;
      totalDeductions += insurance + tax + other;
      totalNet += net;
    }
    try {
      return await db.transaction((txn) async {
        final runId = await txn.insert('payroll_runs', {
          'company_id': companyId,
          'period': period,
          'total_gross_rial': totalGross,
          'total_deductions_rial': totalDeductions,
          'total_net_rial': totalNet,
        });
        for (final line in lines) {
          final employeeId = line['employee_id'] as int?;
          if (employeeId == null)
            throw ArgumentError('کارمند ردیف حقوق مشخص نیست.');
          final emp = await txn.query('employees',
              columns: ['id'],
              where: 'id=? AND company_id=?',
              whereArgs: [employeeId, companyId],
              limit: 1);
          if (emp.isEmpty) throw StateError('کارمند در این شرکت پیدا نشد.');
          final gross = line['gross_rial'] as int;
          final insurance = line['insurance_employee_rial'] as int? ?? 0;
          final tax = line['tax_rial'] as int? ?? 0;
          final other = line['other_deductions_rial'] as int? ?? 0;
          await txn.insert('payroll_lines', {
            'run_id': runId,
            'employee_id': employeeId,
            'gross_rial': gross,
            'insurance_employee_rial': insurance,
            'tax_rial': tax,
            'other_deductions_rial': other,
            'net_rial': gross - insurance - tax - other,
          });
        }
        return runId;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('برای این دوره قبلاً لیست حقوق ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<void> approvePayrollRun(
      int companyId, int runId, String approvedBy) async {
    if (approvedBy.trim().isEmpty)
      throw ArgumentError('تأییدکننده الزامی است.');
    await db.transaction((txn) async {
      final count = await txn.update(
          'payroll_runs',
          {
            'status': 'APPROVED',
            'approved_by': approvedBy.trim(),
            'approved_at': DateTime.now().toIso8601String(),
          },
          where: 'id=? AND company_id=? AND status=?',
          whereArgs: [runId, companyId, 'DRAFT']);
      if (count != 1) throw StateError('لیست حقوق قابل تأیید نیست.');
      await GlPoster.postPayrollRun(txn, companyId: companyId, runId: runId);
    });
  }

  Future<List<Map<String, Object?>>> payrollRuns(int companyId) async {
    return db.query('payroll_runs',
        where: 'company_id=?', whereArgs: [companyId], orderBy: 'period DESC');
  }

  Future<int> addHseIncident(
    int companyId,
    int contractId, {
    required String incidentDate,
    required String kind,
    required String description,
    String severity = 'MEDIUM',
    String? location,
    String? responsibleName,
    String? correctiveAction,
  }) async {
    await _assertContractScope(companyId, contractId);
    if (!_isDate(incidentDate)) throw ArgumentError('تاریخ حادثه معتبر نیست.');
    const kinds = {
      'INCIDENT',
      'NEAR_MISS',
      'UNSAFE_ACT',
      'UNSAFE_CONDITION',
      'INSPECTION',
      'RISK_ASSESSMENT'
    };
    const severities = {'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'};
    if (!kinds.contains(kind))
      throw ArgumentError('نوع رویداد HSE معتبر نیست.');
    if (!severities.contains(severity)) {
      throw ArgumentError('شدت رویداد معتبر نیست.');
    }
    if (description.trim().length < 3) {
      throw ArgumentError('شرح رویداد الزامی است.');
    }
    return db.insert('hse_incidents', {
      'company_id': companyId,
      'contract_id': contractId,
      'incident_date': incidentDate,
      'kind': kind,
      'severity': severity,
      'description': description.trim(),
      'location': location?.trim(),
      'responsible_name': responsibleName?.trim(),
      'corrective_action': correctiveAction?.trim(),
    });
  }

  Future<List<Map<String, Object?>>> hseIncidents(
      int companyId, int contractId) async {
    await _assertContractScope(companyId, contractId);
    return db.query('hse_incidents',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'incident_date DESC, id DESC');
  }
}

bool _isDate(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim());
