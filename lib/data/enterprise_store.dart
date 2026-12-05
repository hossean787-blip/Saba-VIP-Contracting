import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';
import '../enterprise/enterprise_model.dart';
import '../finance/expense_catalog.dart';
import 'gl_posting.dart';
import 'offline_store.dart';

const _currencySeed = <({String code, String name, int decimals})>[
  (code: 'USD', name: 'دلار آمریکا', decimals: 2),
  (code: 'EUR', name: 'یورو', decimals: 2),
  (code: 'AED', name: 'درهم امارات', decimals: 2),
  (code: 'TRY', name: 'لیر ترکیه', decimals: 2),
];

class EnterpriseDocument {
  const EnterpriseDocument({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.byteSize,
    required this.sha256,
    required this.createdAt,
  });
  final int id, byteSize;
  final String fileName, mimeType, sha256, createdAt;
}

/// Tenders, CRM, risk, legal, fleet, FX and approvals. Every conversion to a
/// contract, every fleet cost and every document write is one transaction.
extension EnterpriseStore on OfflineStore {
  Future<void> seedCurrencies() async {
    for (final currency in _currencySeed) {
      await db.insert('currencies', {
        'code': currency.code,
        'name': currency.name,
        'decimals': currency.decimals,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  Future<int> addTender(
    int companyId, {
    required String tenderNo,
    required String title,
    required String clientName,
    required String deadline,
    required int estimatedCostRial,
    required int bidPriceRial,
    int guaranteeRial = 0,
    String? guaranteeExpiry,
    int riskScore = 0,
    String? riskNotes,
  }) async {
    final problem = validateTender(
      tenderNo: tenderNo,
      title: title,
      clientName: clientName,
      deadline: deadline,
      estimatedCostRial: estimatedCostRial,
      bidPriceRial: bidPriceRial,
      guaranteeRial: guaranteeRial,
      guaranteeExpiry: guaranteeExpiry,
      riskScore: riskScore,
    );
    if (problem != null) throw ArgumentError(problem);
    try {
      return await db.insert('tender_opportunities', {
        'company_id': companyId,
        'tender_no': tenderNo.trim(),
        'title': title.trim(),
        'client_name': clientName.trim(),
        'submission_deadline': deadline.trim(),
        'estimated_cost_rial': estimatedCostRial,
        'bid_price_rial': bidPriceRial,
        'guarantee_amount_rial': guaranteeRial,
        'guarantee_expiry':
            guaranteeExpiry?.trim().isEmpty == true ? null : guaranteeExpiry,
        'risk_score': riskScore,
        'risk_notes': riskNotes?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره مناقصه تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> submitTender(int companyId, int tenderId) async {
    final count = await db.update(
        'tender_opportunities',
        {
          'status': 'SUBMITTED',
          'submitted_at':
              DateTime.now().toIso8601String().substring(0, 10),
        },
        where: 'id=? AND company_id=? AND status=?',
        whereArgs: [tenderId, companyId, 'DRAFT']);
    if (count != 1) throw StateError('مناقصه پیش‌نویس پیدا نشد.');
  }

  Future<void> loseTender(int companyId, int tenderId,
      {required String reason}) async {
    if (reason.trim().length < 2) throw ArgumentError('دلیل نتیجه الزامی است.');
    final count = await db.update(
        'tender_opportunities',
        {'status': 'LOST', 'result_reason': reason.trim()},
        where: 'id=? AND company_id=? AND status=?',
        whereArgs: [tenderId, companyId, 'SUBMITTED']);
    if (count != 1) throw StateError('مناقصه ارسال‌شده پیدا نشد.');
  }

  Future<void> cancelTender(int companyId, int tenderId) async {
    final count = await db.update(
        'tender_opportunities', {'status': 'CANCELLED'},
        where: 'id=? AND company_id=? AND status IN (?,?)',
        whereArgs: [tenderId, companyId, 'DRAFT', 'SUBMITTED']);
    if (count != 1) throw StateError('مناقصه قابل لغو پیدا نشد.');
  }

  /// Winning a tender creates the real contract and links both directions.
  Future<int> winTender(
    int companyId,
    int tenderId, {
    required String contractNo,
    required String startDate,
    String? title,
  }) async {
    if (contractNo.trim().isEmpty) throw ArgumentError('شماره قرارداد الزامی است.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(startDate.trim())) {
      throw ArgumentError('تاریخ شروع قرارداد معتبر نیست.');
    }
    return db.transaction((txn) async {
      final rows = await txn.query('tender_opportunities',
          where: 'id=? AND company_id=?', whereArgs: [tenderId, companyId]);
      if (rows.isEmpty) throw StateError('مناقصه پیدا نشد.');
      final tender = rows.single;
      if (tender['status'] != 'SUBMITTED') {
        throw StateError('فقط مناقصه ارسال‌شده قابل تبدیل به قرارداد است.');
      }
      final company = await txn.query('companies',
          columns: ['name'], where: 'id=?', whereArgs: [companyId]);
      final contractId = await _createContract(
        txn,
        companyId: companyId,
        number: contractNo,
        title: (title ?? tender['title']).toString(),
        employer: tender['client_name'].toString(),
        contractor: company.single['name'].toString(),
        startDate: startDate,
        amountRial: tender['bid_price_rial'] as int,
        location: '',
        description: 'تبدیل‌شده از مناقصه ${tender['tender_no']}',
      );
      final updated = await txn.update(
          'tender_opportunities',
          {
            'status': 'WON',
            'contract_id': contractId,
            'result_reason': 'برنده و تبدیل به قرارداد',
          },
          where: 'id=? AND status=?', whereArgs: [tenderId, 'SUBMITTED']);
      if (updated != 1) throw StateError('تبدیل مناقصه انجام نشد.');
      return contractId;
    });
  }

  Future<int> addClient(
    int companyId, {
    required String name,
    String kind = 'COMPANY',
    String phone = '',
    String email = '',
    int creditRating = 3,
    String? notes,
  }) async {
    if (name.trim().length < 2) throw ArgumentError('نام مشتری الزامی است.');
    if (creditRating < 0 || creditRating > 5) {
      throw ArgumentError('اعتبار مشتری بین ۰ تا ۵ است.');
    }
    try {
      return await db.insert('crm_clients', {
        'company_id': companyId,
        'name': name.trim(),
        'kind': kind,
        'phone': phone.trim().isEmpty ? null : phone.trim(),
        'email': email.trim().isEmpty ? null : email.trim(),
        'credit_rating': creditRating,
        'notes': notes?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('مشتری با همین نام ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<int> addInteraction(
    int companyId,
    int clientId, {
    required String date,
    required String channel,
    required String summary,
    String? followUpOn,
  }) async {
    if (CrmChannel.byCode(channel) == null) {
      throw ArgumentError('نوع تعامل معتبر نیست.');
    }
    if (summary.trim().length < 2) throw ArgumentError('خلاصه تعامل الزامی است.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ تعامل معتبر نیست.');
    }
    final scoped = await db.rawQuery(
        'SELECT 1 FROM crm_clients WHERE id=? AND company_id=?',
        [clientId, companyId]);
    if (scoped.isEmpty) throw StateError('مشتری در این شرکت پیدا نشد.');
    return db.insert('crm_interactions', {
      'client_id': clientId,
      'occurred_on': date.trim(),
      'channel': channel,
      'summary': summary.trim(),
      'follow_up_on':
          followUpOn?.trim().isEmpty == true ? null : followUpOn?.trim(),
    });
  }

  Future<void> completeFollowUp(int companyId, int interactionId) async {
    final count = await db.rawUpdate('''
      UPDATE crm_interactions SET is_done=1
      WHERE id=? AND client_id IN (
        SELECT id FROM crm_clients WHERE company_id=?)
    ''', [interactionId, companyId]);
    if (count != 1) throw StateError('پیگیری پیدا نشد.');
  }

  Future<int> addOpportunity(
    int companyId,
    int clientId, {
    required String title,
    required int estimatedValueRial,
    String stage = 'LEAD',
    int? tenderId,
    String? nextAction,
  }) async {
    if (title.trim().length < 2) throw ArgumentError('عنوان فرصت الزامی است.');
    if (estimatedValueRial <= 0) throw ArgumentError('ارزش فرصت معتبر نیست.');
    if (OpportunityStage.byCode(stage) == null) {
      throw ArgumentError('مرحله فرصت معتبر نیست.');
    }
    final scoped = await db.rawQuery(
        'SELECT 1 FROM crm_clients WHERE id=? AND company_id=?',
        [clientId, companyId]);
    if (scoped.isEmpty) throw StateError('مشتری در این شرکت پیدا نشد.');
    return db.insert('crm_opportunities', {
      'client_id': clientId,
      'title': title.trim(),
      'stage': stage,
      'estimated_value_rial': estimatedValueRial,
      'tender_id': tenderId,
      'next_action': nextAction?.trim(),
    });
  }

  /// Converting an opportunity creates the contract and marks it WON atomically.
  Future<int> convertOpportunity(
    int companyId,
    int opportunityId, {
    required String contractNo,
    required String startDate,
    String? title,
  }) async {
    if (contractNo.trim().isEmpty) throw ArgumentError('شماره قرارداد الزامی است.');
    return db.transaction((txn) async {
      final rows = await txn.rawQuery('''
        SELECT o.*, c.name AS client_name, co.name AS company_name
        FROM crm_opportunities o
        JOIN crm_clients c ON c.id=o.client_id
        JOIN companies co ON co.id=c.company_id
        WHERE o.id=? AND c.company_id=? LIMIT 1
      ''', [opportunityId, companyId]);
      if (rows.isEmpty) throw StateError('فرصت تجاری پیدا نشد.');
      final opportunity = rows.single;
      if (opportunity['stage'] == 'WON' && opportunity['contract_id'] != null) {
        throw StateError('این فرصت قبلاً به قرارداد تبدیل شده است.');
      }
      final contractId = await _createContract(
        txn,
        companyId: companyId,
        number: contractNo,
        title: (title ?? opportunity['title']).toString(),
        employer: opportunity['client_name'].toString(),
        contractor: opportunity['company_name'].toString(),
        startDate: startDate,
        amountRial: opportunity['estimated_value_rial'] as int,
        location: '',
        description: 'تبدیل‌شده از فرصت تجاری CRM',
      );
      final updated = await txn.update(
          'crm_opportunities', {'stage': 'WON', 'contract_id': contractId},
          where: 'id=?', whereArgs: [opportunityId]);
      if (updated != 1) throw StateError('تبدیل فرصت انجام نشد.');
      return contractId;
    });
  }

  Future<int> addRisk(
    int companyId,
    int contractId, {
    required String title,
    required String category,
    required int probability,
    required int impact,
    String? owner,
    String? mitigation,
  }) async {
    if (RiskCategory.byCode(category) == null) {
      throw ArgumentError('دسته ریسک معتبر نیست.');
    }
    final problem = validateRisk(
      title: title,
      probability: probability,
      impact: impact,
      actualCostRial: 0,
      actualDelayDays: 0,
    );
    if (problem != null) throw ArgumentError(problem);
    return db.insert('risk_register', {
      'company_id': companyId,
      'contract_id': contractId,
      'title': title.trim(),
      'category': category,
      'probability': probability,
      'impact': impact,
      'score': riskScoreOf(probability: probability, impact: impact),
      'owner': owner?.trim(),
      'mitigation': mitigation?.trim(),
    });
  }

  Future<void> updateRisk(
    int companyId,
    int riskId, {
    required String status,
    required int actualCostRial,
    required int actualDelayDays,
  }) async {
    if (RiskStatus.byCode(status) == null) {
      throw ArgumentError('وضعیت ریسک معتبر نیست.');
    }
    if (actualCostRial < 0 || actualDelayDays < 0) {
      throw ArgumentError('اثر واقعی ریسک معتبر نیست.');
    }
    final count = await db.update(
        'risk_register',
        {
          'status': status,
          'actual_cost_rial': actualCostRial,
          'actual_delay_days': actualDelayDays,
        },
        where: 'id=? AND company_id=?',
        whereArgs: [riskId, companyId]);
    if (count != 1) throw StateError('ریسک پیدا نشد.');
  }

  Future<int> addLegalCase(
    int companyId,
    int contractId, {
    required String title,
    required String kind,
    required String counterparty,
    required int amountClaimedRial,
    int expectedRecoveryRial = 0,
    required String openedOn,
    String? deadlineOn,
    String? description,
  }) async {
    if (LegalKind.byCode(kind) == null) {
      throw ArgumentError('نوع پرونده حقوقی معتبر نیست.');
    }
    final problem = validateLegalCase(
      title: title,
      counterparty: counterparty,
      amountClaimedRial: amountClaimedRial,
      expectedRecoveryRial: expectedRecoveryRial,
      openedOn: openedOn,
      deadlineOn: deadlineOn,
    );
    if (problem != null) throw ArgumentError(problem);
    return db.insert('legal_cases', {
      'company_id': companyId,
      'contract_id': contractId,
      'title': title.trim(),
      'kind': kind,
      'counterparty': counterparty.trim(),
      'amount_claimed_rial': amountClaimedRial,
      'expected_recovery_rial': expectedRecoveryRial,
      'opened_on': openedOn.trim(),
      'deadline_on':
          deadlineOn?.trim().isEmpty == true ? null : deadlineOn?.trim(),
      'description': description?.trim(),
    });
  }

  Future<void> updateLegalStatus(
      int companyId, int caseId, String status) async {
    if (LegalStatus.byCode(status) == null) {
      throw ArgumentError('وضعیت پرونده معتبر نیست.');
    }
    final count = await db.update('legal_cases', {'status': status},
        where: 'id=? AND company_id=?', whereArgs: [caseId, companyId]);
    if (count != 1) throw StateError('پرونده پیدا نشد.');
  }

  Future<int> addEnterpriseDocument(
    int companyId, {
    int? contractId,
    required String entityType,
    required int entityId,
    required String fileName,
    required String mimeType,
    required Uint8List content,
  }) async {
    if (entityType != 'tender' && entityType != 'legal') {
      throw ArgumentError('نوع سند سازمانی معتبر نیست.');
    }
    if (content.isEmpty || content.length > 10485760) {
      throw ArgumentError('حجم فایل باید بین ۱ بایت و ۱۰ مگابایت باشد.');
    }
    final digest = await Sha256().hash(content);
    final sha = digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return db.insert('enterprise_documents', {
      'company_id': companyId,
      'contract_id': contractId,
      'entity_type': entityType,
      'entity_id': entityId,
      'file_name': fileName.trim(),
      'mime_type': mimeType,
      'byte_size': content.length,
      'sha256': sha,
      'content': content,
    });
  }

  Future<List<EnterpriseDocument>> enterpriseDocuments(
    int companyId, {
    required String entityType,
    required int entityId,
  }) async {
    final rows = await db.query('enterprise_documents',
        columns: [
          'id', 'file_name', 'mime_type', 'byte_size', 'sha256', 'created_at'
        ],
        where: 'company_id=? AND entity_type=? AND entity_id=?',
        whereArgs: [companyId, entityType, entityId],
        orderBy: 'id DESC');
    return [
      for (final row in rows)
        EnterpriseDocument(
          id: row['id'] as int,
          fileName: row['file_name'].toString(),
          mimeType: row['mime_type'].toString(),
          byteSize: row['byte_size'] as int,
          sha256: row['sha256'].toString(),
          createdAt: row['created_at'].toString(),
        ),
    ];
  }

  Future<Uint8List> enterpriseDocumentContent(
      int companyId, int documentId) async {
    final rows = await db.query('enterprise_documents',
        columns: ['content'],
        where: 'id=? AND company_id=?',
        whereArgs: [documentId, companyId]);
    if (rows.isEmpty) throw StateError('سند پیدا نشد.');
    return rows.single['content'] as Uint8List;
  }

  Future<int> addFleetAsset(
    int companyId, {
    required String code,
    required String name,
    required String kind,
    String ownership = 'OWNED',
    int hourlyCostRial = 0,
    String? plateNo,
  }) async {
    if (code.trim().isEmpty || name.trim().length < 2) {
      throw ArgumentError('کد و نام ناوگان الزامی است.');
    }
    if (FleetKind.byCode(kind) == null ||
        FleetOwnership.byCode(ownership) == null) {
      throw ArgumentError('نوع یا مالکیت ناوگان معتبر نیست.');
    }
    if (hourlyCostRial < 0) throw ArgumentError('نرخ ساعتی معتبر نیست.');
    try {
      return await db.insert('fleet_assets', {
        'company_id': companyId,
        'code': code.trim(),
        'name': name.trim(),
        'kind': kind,
        'ownership': ownership,
        'hourly_cost_rial': hourlyCostRial,
        'plate_no': plateNo?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('کد ناوگان تکراری است.');
      }
      rethrow;
    }
  }

  /// Records usage and recognises its cost as a real project expense.
  Future<int> recordFleetUsage(
    int companyId,
    int assetId,
    int contractId, {
    required String date,
    required int hoursMilli,
    int fuelCostRial = 0,
    String? operator,
    String? note,
  }) async {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ کارکرد معتبر نیست.');
    }
    return db.transaction((txn) async {
      final assets = await txn.query('fleet_assets',
          where: 'id=? AND company_id=?', whereArgs: [assetId, companyId]);
      if (assets.isEmpty) throw StateError('ماشین یا تجهیز پیدا نشد.');
      final asset = assets.single;
      final cost = fleetUsageCostRial(
        hoursMilli: hoursMilli,
        hourlyCostRial: asset['hourly_cost_rial'] as int,
        fuelCostRial: fuelCostRial,
      );
      int? expenseId;
      if (cost > 0) {
        final category = expenseCategoryByCode('equipment_rental')!;
        final detail = ExpenseDetail(
          categoryCode: category.code,
          detailTitle:
              'کارکرد ${asset['name']} — ${hoursMilli / 1000} ساعت',
          counterpartyName: (operator ?? '').trim().isEmpty
              ? 'ناوگان داخلی شرکت'
              : operator!.trim(),
        );
        final problem = detail.validate();
        if (problem != null) throw ArgumentError(problem);
        expenseId = await txn.insert('expenses', {
          'contract_id': contractId,
          'expense_date': date.trim(),
          'category': category.name,
          'category_code': category.code,
          'detail_title': detail.detailTitle,
          'counterparty_name': detail.counterpartyName,
          'amount_rial': cost,
          'memo': note?.trim(),
        });
      }
      final usageId = await txn.insert('fleet_usages', {
        'asset_id': assetId,
        'contract_id': contractId,
        'work_date': date.trim(),
        'hours_milli': hoursMilli,
        'fuel_cost_rial': fuelCostRial,
        'operator': operator?.trim(),
        'note': note?.trim(),
        'expense_id': expenseId,
      });
      if (expenseId != null) {
        await GlPoster.postLegacyDocument(txn,
            companyId: companyId, sourceType: 'EXPENSE', sourceId: expenseId);
      }
      return usageId;
    });
  }

  Future<int> addFxRate(
    int companyId, {
    required String currencyCode,
    required String date,
    required int rateRial,
    String? source,
  }) async {
    await seedCurrencies();
    if (rateRial <= 0) throw ArgumentError('نرخ ارز باید مثبت باشد.');
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
      throw ArgumentError('تاریخ نرخ ارز معتبر نیست.');
    }
    final currency = await db.query('currencies',
        columns: ['code'], where: 'code=?', whereArgs: [currencyCode]);
    if (currency.isEmpty) throw ArgumentError('ارز انتخاب‌شده تعریف نشده است.');
    try {
      return await db.insert('fx_rates', {
        'company_id': companyId,
        'currency_code': currencyCode,
        'rate_date': date.trim(),
        'rate_rial': rateRial,
        'source': source?.trim(),
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('برای این ارز و تاریخ قبلاً نرخ ثبت شده است.');
      }
      rethrow;
    }
  }

  Future<void> setContractCurrency(
    int companyId,
    int contractId, {
    required String currencyCode,
    required int foreignAmountMinor,
    required int bookingRateRial,
    required String bookingDate,
    String? source,
  }) async {
    await seedCurrencies();
    if (foreignAmountMinor <= 0 || bookingRateRial <= 0) {
      throw ArgumentError('مبلغ ارزی و نرخ ثبت معتبر نیستند.');
    }
    final contract = await db.query('contracts',
        columns: ['id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد پیدا نشد.');
    await db.insert(
        'contract_currencies',
        {
          'contract_id': contractId,
          'currency_code': currencyCode,
          'foreign_amount_minor': foreignAmountMinor,
          'booking_rate_rial': bookingRateRial,
          'booking_date': bookingDate.trim(),
          'source': source?.trim(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<Map<String, Object?>>> tenders(int companyId) =>
      db.rawQuery('''
        SELECT t.*, c.title AS contract_title,
          (t.bid_price_rial - t.estimated_cost_rial) AS profit_rial
        FROM tender_opportunities t
        LEFT JOIN contracts c ON c.id=t.contract_id
        WHERE t.company_id=?
        ORDER BY t.submission_deadline DESC, t.id DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> crmClients(int companyId) =>
      db.rawQuery('''
        SELECT c.*,
          (SELECT COUNT(*) FROM crm_interactions i WHERE i.client_id=c.id)
            AS interaction_count,
          (SELECT COUNT(*) FROM crm_opportunities o WHERE o.client_id=c.id)
            AS opportunity_count,
          (SELECT MAX(i.occurred_on) FROM crm_interactions i
            WHERE i.client_id=c.id) AS last_contact
        FROM crm_clients c WHERE c.company_id=? ORDER BY c.name
      ''', [companyId]);

  Future<List<Map<String, Object?>>> crmInteractions(int companyId) =>
      db.rawQuery('''
        SELECT i.*, c.name AS client_name
        FROM crm_interactions i JOIN crm_clients c ON c.id=i.client_id
        WHERE c.company_id=?
        ORDER BY i.occurred_on DESC, i.id DESC LIMIT 300
      ''', [companyId]);

  Future<List<Map<String, Object?>>> crmOpportunities(int companyId) =>
      db.rawQuery('''
        SELECT o.*, c.name AS client_name
        FROM crm_opportunities o JOIN crm_clients c ON c.id=o.client_id
        WHERE c.company_id=? ORDER BY o.id DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> risks(int companyId) =>
      db.rawQuery('''
        SELECT r.*, c.title AS contract_title, c.contract_no
        FROM risk_register r JOIN contracts c ON c.id=r.contract_id
        WHERE r.company_id=?
        ORDER BY r.score DESC, r.id DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> legalCases(int companyId) =>
      db.rawQuery('''
        SELECT l.*, c.title AS contract_title, c.contract_no
        FROM legal_cases l JOIN contracts c ON c.id=l.contract_id
        WHERE l.company_id=?
        ORDER BY l.deadline_on IS NULL, l.deadline_on, l.id DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> fleetAssets(int companyId) =>
      db.rawQuery('''
        SELECT a.*,
          (SELECT COALESCE(SUM(u.hours_milli),0) FROM fleet_usages u
            WHERE u.asset_id=a.id) AS total_hours_milli,
          (SELECT COALESCE(SUM(e.amount_rial),0) FROM fleet_usages u
            JOIN expenses e ON e.id=u.expense_id WHERE u.asset_id=a.id)
            AS total_cost_rial
        FROM fleet_assets a WHERE a.company_id=? ORDER BY a.code
      ''', [companyId]);

  Future<List<Map<String, Object?>>> fleetUsages(int companyId) =>
      db.rawQuery('''
        SELECT u.*, a.name AS asset_name, a.code AS asset_code,
          c.title AS contract_title, c.contract_no,
          COALESCE(e.amount_rial,0) AS recognized_cost_rial
        FROM fleet_usages u
        JOIN fleet_assets a ON a.id=u.asset_id
        JOIN contracts c ON c.id=u.contract_id
        LEFT JOIN expenses e ON e.id=u.expense_id
        WHERE a.company_id=?
        ORDER BY u.work_date DESC, u.id DESC LIMIT 300
      ''', [companyId]);

  Future<List<Map<String, Object?>>> fxRates(int companyId) async {
    await seedCurrencies();
    return db.rawQuery('''
      SELECT f.*, cu.name AS currency_name, cu.decimals
      FROM fx_rates f JOIN currencies cu ON cu.code=f.currency_code
      WHERE f.company_id=? ORDER BY f.rate_date DESC, f.id DESC LIMIT 200
    ''', [companyId]);
  }

  Future<List<Map<String, Object?>>> fxContracts(int companyId) => db.rawQuery(
      '''
      SELECT cc.*, c.title AS contract_title, c.contract_no,
        cu.name AS currency_name, cu.decimals,
        (SELECT f.rate_rial FROM fx_rates f
          WHERE f.company_id=c.company_id
            AND f.currency_code=cc.currency_code
          ORDER BY f.rate_date DESC LIMIT 1) AS current_rate_rial
      FROM contract_currencies cc
      JOIN contracts c ON c.id=cc.contract_id
      JOIN currencies cu ON cu.code=cc.currency_code
      WHERE c.company_id=?
      ORDER BY cc.booking_date DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> statementsForApproval(int companyId) =>
      db.rawQuery('''
        SELECT s.id, s.statement_no, s.statement_date, s.gross_rial,
          s.status, c.title AS contract_title, c.contract_no, s.contract_id
        FROM statements s JOIN contracts c ON c.id=s.contract_id
        WHERE c.company_id=?
        ORDER BY s.statement_date DESC, s.id DESC LIMIT 100
      ''', [companyId]);

  Future<List<Map<String, Object?>>> approvalRequests(int companyId) =>
      db.rawQuery('''
        SELECT r.*, c.title AS contract_title,
          (SELECT COUNT(*) FROM approval_steps s WHERE s.request_id=r.id)
            AS step_count,
          (SELECT COUNT(*) FROM approval_steps s
            WHERE s.request_id=r.id AND s.status='APPROVED') AS approved_count
        FROM approval_requests r
        LEFT JOIN contracts c ON c.id=r.contract_id
        WHERE r.company_id=?
        ORDER BY CASE r.status WHEN 'PENDING' THEN 0 ELSE 1 END, r.id DESC
      ''', [companyId]);

  Future<List<Map<String, Object?>>> approvalSteps(int requestId) =>
      db.query('approval_steps',
          where: 'request_id=?', whereArgs: [requestId], orderBy: 'step_no');

  Future<int> createApprovalRequest(
    int companyId, {
    int? contractId,
    required String entityType,
    required int entityId,
    required String title,
    required List<ApprovalStepDraft> steps,
  }) async {
    if (ApprovalEntity.byCode(entityType) == null) {
      throw ArgumentError('نوع سند گردش تأیید معتبر نیست.');
    }
    final problem = validateApprovalSteps(steps);
    if (problem != null) throw ArgumentError(problem);
    if (title.trim().length < 2) throw ArgumentError('عنوان درخواست الزامی است.');
    return db.transaction((txn) async {
      final scoped = await _entityScope(
          txn, companyId, entityType, entityId, contractId);
      if (!scoped) throw StateError('سند موردنظر در این شرکت پیدا نشد.');
      final requestId = await txn.insert('approval_requests', {
        'company_id': companyId,
        'contract_id': contractId,
        'entity_type': entityType,
        'entity_id': entityId,
        'title': title.trim(),
      });
      for (var index = 0; index < steps.length; index++) {
        await txn.insert('approval_steps', {
          'request_id': requestId,
          'step_no': index + 1,
          'approver_name': steps[index].approverName.trim(),
          'substitute_name': steps[index].substituteName?.trim(),
        });
      }
      return requestId;
    });
  }

  Future<bool> _entityScope(DatabaseExecutor txn, int companyId,
      String entityType, int entityId, int? contractId) async {
    switch (entityType) {
      case 'contract':
        final rows = await txn.query('contracts',
            columns: ['id'],
            where: 'id=? AND company_id=?',
            whereArgs: [entityId, companyId]);
        return rows.isNotEmpty;
      case 'expense':
        final rows = await txn.rawQuery('''
          SELECT 1 FROM expenses e JOIN contracts c ON c.id=e.contract_id
          WHERE e.id=? AND c.company_id=?
        ''', [entityId, companyId]);
        return rows.isNotEmpty;
      case 'statement':
        final rows = await txn.rawQuery('''
          SELECT 1 FROM statements s JOIN contracts c ON c.id=s.contract_id
          WHERE s.id=? AND c.company_id=?
        ''', [entityId, companyId]);
        return rows.isNotEmpty;
      case 'tender':
        final rows = await txn.query('tender_opportunities',
            columns: ['id'],
            where: 'id=? AND company_id=?',
            whereArgs: [entityId, companyId]);
        return rows.isNotEmpty;
    }
    return false;
  }

  Future<void> decideApprovalStep(
    int companyId,
    int requestId,
    int stepNo, {
    required bool approve,
    required String approverName,
    String? note,
  }) async {
    if (approverName.trim().length < 2) {
      throw ArgumentError('نام تأییدکننده الزامی است.');
    }
    await db.transaction((txn) async {
      final requests = await txn.query('approval_requests',
          where: 'id=? AND company_id=?',
          whereArgs: [requestId, companyId]);
      if (requests.isEmpty) throw StateError('درخواست تأیید پیدا نشد.');
      final request = requests.single;
      if (request['status'] != 'PENDING') {
        throw StateError('این درخواست قبلاً تصمیم‌گیری شده است.');
      }
      final steps = await txn.query('approval_steps',
          where: 'request_id=? AND step_no=?',
          whereArgs: [requestId, stepNo]);
      if (steps.isEmpty) throw StateError('مرحله تأیید پیدا نشد.');
      if (steps.single['status'] != 'PENDING') {
        throw StateError('این مرحله قبلاً بررسی شده است.');
      }
      final now = DateTime.now().toIso8601String();
      final updatedStep = await txn.update(
          'approval_steps',
          {
            'status': approve ? 'APPROVED' : 'REJECTED',
            'decided_at': now,
            'note': (note ?? '').trim().isEmpty ? null : note!.trim(),
          },
          where: 'id=? AND status=?',
          whereArgs: [steps.single['id'], 'PENDING']);
      if (updatedStep != 1) throw StateError('ثبت تصمیم انجام نشد.');
      if (!approve) {
        await txn.update(
            'approval_requests',
            {
              'status': 'REJECTED',
              'reason': (note ?? '').trim().isEmpty
                  ? 'رد در مرحله $stepNo توسط ${approverName.trim()}'
                  : note!.trim(),
              'decided_at': now,
            },
            where: 'id=?', whereArgs: [requestId]);
        return;
      }
      final pending = await txn.rawQuery(
          "SELECT COUNT(*) AS n FROM approval_steps WHERE request_id=? AND status!='APPROVED'",
          [requestId]);
      if ((pending.single['n'] as int) > 0) return;
      await txn.update(
          'approval_requests',
          {
            'status': 'APPROVED',
            'reason': 'تأیید همه مراحل',
            'decided_at': now,
          },
          where: 'id=?', whereArgs: [requestId]);
      if (request['entity_type'] == 'statement') {
        await txn.update(
            'statements', {'status': 'APPROVED'},
            where: 'id=?', whereArgs: [request['entity_id']]);
      }
    });
  }

  Future<int> _createContract(
    DatabaseExecutor txn, {
    required int companyId,
    required String number,
    required String title,
    required String employer,
    required String contractor,
    required String startDate,
    required int amountRial,
    required String location,
    required String description,
  }) async {
    Future<int> party(String name) async {
      final existing = await txn.query('parties',
          columns: ['id'],
          where: 'company_id=? AND full_name=?',
          whereArgs: [companyId, name.trim()],
          limit: 1);
      if (existing.isNotEmpty) return existing.first['id'] as int;
      return txn.insert('parties', {
        'company_id': companyId,
        'full_name': name.trim(),
        'type': 'COMPANY',
      });
    }

    return txn.insert('contracts', {
      'company_id': companyId,
      'contract_no': number.trim(),
      'title': title.trim(),
      'employer_party_id': await party(employer),
      'contractor_party_id': await party(contractor),
      'start_date': startDate,
      'amount_rial': amountRial,
      'location': location,
      'scope_of_work': description,
    });
  }
}
