import 'package:sqflite/sqflite.dart';

import 'gl_posting.dart';
import 'offline_store.dart';

class SalesLineDraft {
  const SalesLineDraft({
    required this.title,
    required this.quantityMilli,
    required this.unitPriceRial,
  });

  final String title;
  final int quantityMilli;
  final int unitPriceRial;

  int get totalRial => (quantityMilli * unitPriceRial) ~/ 1000;
}

class SalesInvoiceDraft {
  const SalesInvoiceDraft({
    required this.customerId,
    required this.invoiceNo,
    required this.invoiceDate,
    required this.lines,
    this.contractId,
    this.dueDate,
    this.description,
    this.vatBp = 1000,
  });

  final int customerId;
  final String invoiceNo;
  final String invoiceDate;
  final List<SalesLineDraft> lines;
  final int? contractId;
  final String? dueDate;
  final String? description;
  final int vatBp;
}

class SalesTotals {
  const SalesTotals({
    required this.invoiceCount,
    required this.subtotalRial,
    required this.vatRial,
    required this.totalRial,
    required this.receivedRial,
    required this.outstandingRial,
  });

  final int invoiceCount;
  final int subtotalRial;
  final int vatRial;
  final int totalRial;
  final int receivedRial;
  final int outstandingRial;
}

class AssetDraft {
  const AssetDraft({
    required this.categoryId,
    required this.code,
    required this.title,
    required this.acquisitionDate,
    required this.costRial,
    required this.usefulLifeMonths,
    this.contractId,
    this.location,
    this.custodian,
    this.salvageRial = 0,
  });

  final int categoryId;
  final String code;
  final String title;
  final String acquisitionDate;
  final int costRial;
  final int usefulLifeMonths;
  final int? contractId;
  final String? location;
  final String? custodian;
  final int salvageRial;
}

class PeriodCloseResult {
  const PeriodCloseResult({
    required this.periodId,
    required this.journalCount,
    required this.debitTotalRial,
    required this.creditTotalRial,
    required this.closingEntryId,
    required this.openingBalancesWritten,
  });

  final int periodId;
  final int journalCount;
  final int debitTotalRial;
  final int creditTotalRial;
  final int closingEntryId;
  final int openingBalancesWritten;
}

bool _isDate(String value) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value);

extension ErpV16Store on OfflineStore {
  // ---------------------------------------------------------------------------
  // Sales and invoicing
  // ---------------------------------------------------------------------------

  Future<int> addCustomer(
    int companyId, {
    required String name,
    String? nationalId,
    String? phone,
    String? address,
    int creditLimitRial = 0,
  }) async {
    if (name.trim().length < 2) throw ArgumentError('نام مشتری الزامی است.');
    if (creditLimitRial < 0) throw ArgumentError('سقف اعتبار معتبر نیست.');
    try {
      return await db.insert('customers', {
        'company_id': companyId,
        'name': name.trim(),
        'national_id': nationalId?.trim(),
        'phone': phone?.trim(),
        'address': address?.trim(),
        'credit_limit_rial': creditLimitRial,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('نام مشتری تکراری است.');
      }
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> customers(int companyId) =>
      db.query('customers',
          where: 'company_id=?', whereArgs: [companyId], orderBy: 'name');

  Future<int> createSalesInvoice(int companyId, SalesInvoiceDraft draft) async {
    if (draft.invoiceNo.trim().isEmpty)
      throw ArgumentError('شماره فاکتور الزامی است.');
    if (!_isDate(draft.invoiceDate))
      throw ArgumentError('تاریخ فاکتور معتبر نیست.');
    if (draft.dueDate != null && !_isDate(draft.dueDate!))
      throw ArgumentError('تاریخ سررسید معتبر نیست.');
    if (draft.lines.isEmpty) throw ArgumentError('ردیف فاکتور خالی است.');
    if (draft.vatBp < 0 || draft.vatBp > 10000)
      throw ArgumentError('نرخ ارزش افزوده معتبر نیست.');
    final customer = await db.query('customers',
        columns: ['id'],
        where: 'id=? AND company_id=?',
        whereArgs: [draft.customerId, companyId],
        limit: 1);
    if (customer.isEmpty) throw StateError('مشتری در این شرکت پیدا نشد.');
    if (draft.contractId != null) {
      final contract = await db.query('contracts',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [draft.contractId, companyId],
          limit: 1);
      if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    }
    var subtotal = 0;
    for (final line in draft.lines) {
      if (line.title.trim().length < 2 ||
          line.quantityMilli <= 0 ||
          line.unitPriceRial <= 0) {
        throw ArgumentError('ردیف فاکتور معتبر نیست.');
      }
      subtotal += line.totalRial;
    }
    final vat = (subtotal * draft.vatBp) ~/ 10000;
    try {
      return await db.transaction((txn) async {
        final id = await txn.insert('sales_invoices', {
          'company_id': companyId,
          'contract_id': draft.contractId,
          'customer_id': draft.customerId,
          'invoice_no': draft.invoiceNo.trim(),
          'invoice_date': draft.invoiceDate,
          'due_date': draft.dueDate,
          'description': draft.description?.trim(),
          'subtotal_rial': subtotal,
          'vat_rial': vat,
          'total_rial': subtotal + vat,
        });
        for (final line in draft.lines) {
          await txn.insert('sales_invoice_lines', {
            'invoice_id': id,
            'title': line.title.trim(),
            'quantity_milli': line.quantityMilli,
            'unit_price_rial': line.unitPriceRial,
            'line_total_rial': line.totalRial,
          });
        }
        return id;
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره فاکتور تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> approveSalesInvoice(
      int companyId, int invoiceId, String approvedBy) async {
    if (approvedBy.trim().isEmpty)
      throw ArgumentError('تأییدکننده الزامی است.');
    await db.transaction((txn) async {
      final count = await txn.update(
          'sales_invoices',
          {
            'status': 'APPROVED',
            'approved_by': approvedBy.trim(),
            'approved_at': DateTime.now().toIso8601String(),
          },
          where: 'id=? AND company_id=? AND status=?',
          whereArgs: [invoiceId, companyId, 'DRAFT']);
      if (count != 1) throw StateError('فاکتور قابل تأیید نیست.');
      await GlPoster.postSalesInvoice(txn,
          companyId: companyId, invoiceId: invoiceId);
    });
  }

  Future<void> cancelSalesInvoice(
      int companyId, int invoiceId, String reason) async {
    await db.transaction((txn) async {
      final rows = await txn.query('sales_invoices',
          where: 'id=? AND company_id=?',
          whereArgs: [invoiceId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('فاکتور پیدا نشد.');
      final status = rows.single['status'] as String;
      if (status == 'CANCELLED') return;
      final entry = await txn.query('journal_entries',
          columns: ['id'],
          where: 'company_id=? AND idempotency_key=?',
          whereArgs: [companyId, 'SINV-$invoiceId'],
          limit: 1);
      if (entry.isNotEmpty) {
        await GlPoster.reverse(
          txn,
          companyId: companyId,
          entryId: entry.first['id'] as int,
          entryDate: DateTime.now().toIso8601String().substring(0, 10),
          reason: reason.trim().isEmpty ? 'ابطال فاکتور فروش' : reason.trim(),
        );
      }
      await txn.update('sales_invoices', {'status': 'CANCELLED'},
          where: 'id=? AND company_id=?', whereArgs: [invoiceId, companyId]);
    });
  }

  Future<int> addCustomerReceipt(
    int companyId, {
    required int customerId,
    required String receiptDate,
    required int amountRial,
    int? invoiceId,
    String paymentMethod = 'TRANSFER',
    String? referenceNo,
  }) async {
    if (!_isDate(receiptDate)) throw ArgumentError('تاریخ دریافت معتبر نیست.');
    if (amountRial <= 0) throw ArgumentError('مبلغ دریافت معتبر نیست.');
    return db.transaction((txn) async {
      final customer = await txn.query('customers',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [customerId, companyId],
          limit: 1);
      if (customer.isEmpty) throw StateError('مشتری پیدا نشد.');
      if (invoiceId != null) {
        final invoice = await txn.query('sales_invoices',
            columns: ['id'],
            where: 'id=? AND company_id=? AND customer_id=?',
            whereArgs: [invoiceId, companyId, customerId],
            limit: 1);
        if (invoice.isEmpty) throw StateError('فاکتور مشتری پیدا نشد.');
      }
      final id = await txn.insert('customer_receipts', {
        'company_id': companyId,
        'customer_id': customerId,
        'invoice_id': invoiceId,
        'receipt_date': receiptDate,
        'amount_rial': amountRial,
        'payment_method': paymentMethod,
        'reference_no': referenceNo?.trim(),
      });
      await GlPoster.postCustomerReceipt(txn,
          companyId: companyId, receiptId: id);
      return id;
    });
  }

  Future<int> createSalesReturn(
    int companyId, {
    required int invoiceId,
    required String returnNo,
    required String returnDate,
    required int amountRial,
    int vatRial = 0,
    String? reason,
  }) async {
    if (!_isDate(returnDate)) throw ArgumentError('تاریخ برگشت معتبر نیست.');
    if (amountRial <= 0 || vatRial < 0) {
      throw ArgumentError('مبلغ برگشت معتبر نیست.');
    }
    return db.transaction((txn) async {
      final invoice = await txn.query('sales_invoices',
          columns: ['total_rial'],
          where: 'id=? AND company_id=?',
          whereArgs: [invoiceId, companyId],
          limit: 1);
      if (invoice.isEmpty) throw StateError('فاکتور پیدا نشد.');
      if (amountRial + vatRial > (invoice.single['total_rial'] as int)) {
        throw ArgumentError('مبلغ برگشت از فاکتور بیشتر است.');
      }
      return txn.insert('sales_returns', {
        'company_id': companyId,
        'invoice_id': invoiceId,
        'return_no': returnNo.trim(),
        'return_date': returnDate,
        'amount_rial': amountRial,
        'vat_rial': vatRial,
        'reason': reason?.trim(),
      });
    });
  }

  Future<void> approveSalesReturn(
      int companyId, int returnId, String approvedBy) async {
    await db.transaction((txn) async {
      final count = await txn.update(
          'sales_returns',
          {
            'status': 'APPROVED',
            'approved_by': approvedBy.trim(),
          },
          where: 'id=? AND company_id=? AND status=?',
          whereArgs: [returnId, companyId, 'DRAFT']);
      if (count != 1) throw StateError('برگشت از فروش قابل تأیید نیست.');
      await GlPoster.postSalesReturn(txn,
          companyId: companyId, returnId: returnId);
    });
  }

  Future<SalesTotals> salesTotals(int companyId) async {
    final invoice = await db.rawQuery('''
      SELECT COUNT(*) AS c, COALESCE(SUM(subtotal_rial),0) AS s,
        COALESCE(SUM(vat_rial),0) AS v, COALESCE(SUM(total_rial),0) AS t
      FROM sales_invoices WHERE company_id=? AND status='APPROVED'
    ''', [companyId]);
    final received = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS r FROM customer_receipts
      WHERE company_id=?
    ''', [companyId]);
    final returned = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial + vat_rial),0) AS r FROM sales_returns
      WHERE company_id=? AND status='APPROVED'
    ''', [companyId]);
    final total = invoice.first['t'] as int;
    final receivedTotal = received.first['r'] as int;
    final returnedTotal = returned.first['r'] as int;
    return SalesTotals(
      invoiceCount: invoice.first['c'] as int,
      subtotalRial: invoice.first['s'] as int,
      vatRial: invoice.first['v'] as int,
      totalRial: total,
      receivedRial: receivedTotal,
      outstandingRial: total - receivedTotal - returnedTotal < 0
          ? 0
          : total - receivedTotal - returnedTotal,
    );
  }

  Future<int> customerBalance(int companyId, int customerId) async {
    final invoices = await db.rawQuery('''
      SELECT COALESCE(SUM(total_rial),0) AS t FROM sales_invoices
      WHERE company_id=? AND customer_id=? AND status='APPROVED'
    ''', [companyId, customerId]);
    final receipts = await db.rawQuery('''
      SELECT COALESCE(SUM(amount_rial),0) AS t FROM customer_receipts
      WHERE company_id=? AND customer_id=?
    ''', [companyId, customerId]);
    final returns = await db.rawQuery('''
      SELECT COALESCE(SUM(r.amount_rial + r.vat_rial),0) AS t
      FROM sales_returns r JOIN sales_invoices i ON i.id=r.invoice_id
      WHERE r.company_id=? AND i.customer_id=? AND r.status='APPROVED'
    ''', [companyId, customerId]);
    return (invoices.first['t'] as int) -
        (receipts.first['t'] as int) -
        (returns.first['t'] as int);
  }

  // ---------------------------------------------------------------------------
  // Fixed assets
  // ---------------------------------------------------------------------------

  Future<int> addAssetCategory(
    int companyId, {
    required String name,
    int usefulLifeMonths = 60,
    int salvageBp = 0,
  }) async {
    if (name.trim().length < 2) throw ArgumentError('نام طبقه الزامی است.');
    if (usefulLifeMonths <= 0) throw ArgumentError('عمر مفید معتبر نیست.');
    if (salvageBp < 0 || salvageBp > 10000) {
      throw ArgumentError('درصد ارزش اسقاط معتبر نیست.');
    }
    return db.insert('asset_categories', {
      'company_id': companyId,
      'name': name.trim(),
      'useful_life_months': usefulLifeMonths,
      'salvage_bp': salvageBp,
    });
  }

  Future<int> createFixedAsset(int companyId, AssetDraft draft,
      {String? approvedBy}) async {
    if (draft.code.trim().isEmpty || draft.title.trim().length < 2) {
      throw ArgumentError('کد و عنوان دارایی الزامی است.');
    }
    if (!_isDate(draft.acquisitionDate)) {
      throw ArgumentError('تاریخ تحصیل معتبر نیست.');
    }
    if (draft.costRial <= 0 ||
        draft.salvageRial < 0 ||
        draft.salvageRial > draft.costRial) {
      throw ArgumentError('بهای دارایی معتبر نیست.');
    }
    if (draft.usefulLifeMonths <= 0) {
      throw ArgumentError('عمر مفید معتبر نیست.');
    }
    return db.transaction((txn) async {
      final category = await txn.query('asset_categories',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [draft.categoryId, companyId],
          limit: 1);
      if (category.isEmpty) throw StateError('طبقه دارایی پیدا نشد.');
      if (draft.contractId != null) {
        final contract = await txn.query('contracts',
            columns: ['id'],
            where: 'id=? AND company_id=?',
            whereArgs: [draft.contractId, companyId],
            limit: 1);
        if (contract.isEmpty) throw StateError('قرارداد پیدا نشد.');
      }
      final id = await txn.insert('fixed_assets', {
        'company_id': companyId,
        'contract_id': draft.contractId,
        'category_id': draft.categoryId,
        'code': draft.code.trim(),
        'title': draft.title.trim(),
        'location': draft.location?.trim(),
        'custodian': draft.custodian?.trim(),
        'acquisition_date': draft.acquisitionDate,
        'cost_rial': draft.costRial,
        'salvage_rial': draft.salvageRial,
        'useful_life_months': draft.usefulLifeMonths,
      });
      await GlPoster.postAssetAcquisition(
        txn,
        companyId: companyId,
        assetId: id,
        entryDate: draft.acquisitionDate,
        description: 'تحصیل دارایی ثابت ${draft.code.trim()}',
        approvedBy: approvedBy,
      );
      return id;
    });
  }

  Future<List<Map<String, Object?>>> fixedAssets(int companyId) async {
    return db.rawQuery('''
      SELECT a.*, c.name AS category_name,
        COALESCE((SELECT SUM(amount_rial) FROM asset_depreciation
          WHERE asset_id=a.id),0) AS accumulated_rial
      FROM fixed_assets a JOIN asset_categories c ON c.id=a.category_id
      WHERE a.company_id=? ORDER BY a.code
    ''', [companyId]);
  }

  Future<int> depreciateAsset(
    int companyId, {
    required int assetId,
    required String period,
  }) async {
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(period)) {
      throw ArgumentError('دوره استهلاک معتبر نیست (YYYY-MM).');
    }
    return db.transaction((txn) async {
      final rows = await txn.query('fixed_assets',
          where: 'id=? AND company_id=?',
          whereArgs: [assetId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('دارایی پیدا نشد.');
      final asset = rows.single;
      if (asset['status'] != 'ACTIVE') throw StateError('دارایی فعال نیست.');
      final cost = asset['cost_rial'] as int;
      final salvage = asset['salvage_rial'] as int;
      final life = asset['useful_life_months'] as int;
      final depreciable = cost - salvage;
      final monthly = depreciable ~/ life;
      if (monthly <= 0) return 0;
      final accumulatedRow = await txn.rawQuery(
          'SELECT COALESCE(SUM(amount_rial),0) AS s FROM asset_depreciation '
          'WHERE asset_id=?',
          [assetId]);
      final accumulated = accumulatedRow.first['s'] as int;
      final remaining = depreciable - accumulated;
      if (remaining <= 0) throw StateError('دارایی کاملاً مستهلک شده است.');
      final amount = monthly > remaining ? remaining : monthly;
      final id = await txn.insert('asset_depreciation', {
        'asset_id': assetId,
        'period': period,
        'amount_rial': amount,
      });
      await GlPoster.postDepreciation(txn,
          companyId: companyId, depreciationId: id);
      return id;
    });
  }

  Future<void> transferAsset(
    int companyId, {
    required int assetId,
    required String transferDate,
    required String toLocation,
    String? custodian,
    String? note,
  }) async {
    if (!_isDate(transferDate)) throw ArgumentError('تاریخ انتقال معتبر نیست.');
    if (toLocation.trim().length < 2)
      throw ArgumentError('مقصد انتقال الزامی است.');
    await db.transaction((txn) async {
      final rows = await txn.query('fixed_assets',
          where: 'id=? AND company_id=?',
          whereArgs: [assetId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('دارایی پیدا نشد.');
      final from = rows.single['location']?.toString();
      await txn.insert('asset_transfers', {
        'asset_id': assetId,
        'transfer_date': transferDate,
        'from_location': from,
        'to_location': toLocation.trim(),
        'custodian': custodian?.trim(),
        'note': note?.trim(),
      });
      await txn.update(
          'fixed_assets',
          {
            'location': toLocation.trim(),
            if (custodian != null) 'custodian': custodian.trim(),
          },
          where: 'id=? AND company_id=?',
          whereArgs: [assetId, companyId]);
    });
  }

  Future<void> disposeAsset(
    int companyId, {
    required int assetId,
    required String disposalDate,
    int proceedsRial = 0,
    String? reason,
    String? approvedBy,
  }) async {
    if (!_isDate(disposalDate))
      throw ArgumentError('تاریخ واگذاری معتبر نیست.');
    if (proceedsRial < 0) throw ArgumentError('مبلغ واگذاری معتبر نیست.');
    await db.transaction((txn) async {
      final rows = await txn.query('fixed_assets',
          where: 'id=? AND company_id=?',
          whereArgs: [assetId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('دارایی پیدا نشد.');
      if (rows.single['status'] != 'ACTIVE')
        throw StateError('دارایی فعال نیست.');
      await txn.insert('asset_disposals', {
        'asset_id': assetId,
        'disposal_date': disposalDate,
        'proceeds_rial': proceedsRial,
        'reason': reason?.trim(),
        'approved_by': approvedBy?.trim(),
      });
      await GlPoster.postAssetDisposal(txn,
          companyId: companyId, assetId: assetId);
      await txn.update('fixed_assets', {'status': 'DISPOSED'},
          where: 'id=? AND company_id=?', whereArgs: [assetId, companyId]);
    });
  }

  // ---------------------------------------------------------------------------
  // Correspondence and archiving
  // ---------------------------------------------------------------------------

  Future<int> registerLetter(
    int companyId, {
    required String direction,
    required String letterNo,
    required String letterDate,
    required String subject,
    int? contractId,
    String? body,
    String? sender,
    String? receiver,
  }) async {
    if (!const {'IN', 'OUT'}.contains(direction))
      throw ArgumentError('جهت نامه معتبر نیست.');
    if (letterNo.trim().isEmpty) throw ArgumentError('شماره نامه الزامی است.');
    if (!_isDate(letterDate)) throw ArgumentError('تاریخ نامه معتبر نیست.');
    if (subject.trim().length < 2)
      throw ArgumentError('موضوع نامه الزامی است.');
    if (contractId != null) {
      final contract = await db.query('contracts',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [contractId, companyId],
          limit: 1);
      if (contract.isEmpty) throw StateError('قرارداد پیدا نشد.');
    }
    try {
      return await db.insert('correspondence', {
        'company_id': companyId,
        'contract_id': contractId,
        'direction': direction,
        'letter_no': letterNo.trim(),
        'letter_date': letterDate,
        'subject': subject.trim(),
        'body': body?.trim(),
        'sender': sender?.trim(),
        'receiver': receiver?.trim(),
        'status': 'REGISTERED',
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('شماره نامه تکراری است.');
      }
      rethrow;
    }
  }

  Future<void> routeLetter(
    int companyId, {
    required int letterId,
    required String action,
    required String routedTo,
    String? note,
    String? actor,
  }) async {
    if (action.trim().length < 2 || routedTo.trim().length < 2) {
      throw ArgumentError('اقدام و مقصد ارجاع الزامی است.');
    }
    await db.transaction((txn) async {
      final rows = await txn.query('correspondence',
          columns: ['id'],
          where: 'id=? AND company_id=?',
          whereArgs: [letterId, companyId],
          limit: 1);
      if (rows.isEmpty) throw StateError('نامه پیدا نشد.');
      await txn.insert('correspondence_routes', {
        'letter_id': letterId,
        'action': action.trim(),
        'routed_to': routedTo.trim(),
        'note': note?.trim(),
        'actor': actor?.trim(),
      });
      await txn.update(
          'correspondence',
          {
            'status': 'ROUTED',
            'current_holder': routedTo.trim(),
            'version': (await _letterVersion(txn, letterId)) + 1,
          },
          where: 'id=? AND company_id=?',
          whereArgs: [letterId, companyId]);
    });
  }

  Future<int> _letterVersion(DatabaseExecutor txn, int letterId) async {
    final rows = await txn.query('correspondence',
        columns: ['version'], where: 'id=?', whereArgs: [letterId], limit: 1);
    return rows.isEmpty ? 1 : rows.first['version'] as int;
  }

  Future<void> setLetterStatus(
      int companyId, int letterId, String status) async {
    if (!const {'REGISTERED', 'ROUTED', 'APPROVED', 'ARCHIVED'}
        .contains(status)) {
      throw ArgumentError('وضعیت نامه معتبر نیست.');
    }
    final count = await db.update(
        'correspondence', {'status': status, 'current_holder': null},
        where: 'id=? AND company_id=?', whereArgs: [letterId, companyId]);
    if (count != 1) throw StateError('نامه پیدا نشد.');
  }

  Future<List<Map<String, Object?>>> letters(
    int companyId, {
    String? direction,
    String? query,
    int? contractId,
  }) {
    final where = <String>['company_id=?'];
    final args = <Object?>[companyId];
    if (direction != null) {
      where.add('direction=?');
      args.add(direction);
    }
    if (contractId != null) {
      where.add('contract_id=?');
      args.add(contractId);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(subject LIKE ? OR letter_no LIKE ? OR body LIKE ?)');
      final like = '%${query.trim()}%';
      args.addAll([like, like, like]);
    }
    return db.query('correspondence',
        where: where.join(' AND '),
        whereArgs: args,
        orderBy: 'letter_date DESC, id DESC');
  }

  Future<List<Map<String, Object?>>> letterRoutes(int letterId) =>
      db.query('correspondence_routes',
          where: 'letter_id=?', whereArgs: [letterId], orderBy: 'id ASC');

  // ---------------------------------------------------------------------------
  // Fiscal periods and closing
  // ---------------------------------------------------------------------------

  Future<int> createFiscalPeriod(
    int companyId, {
    required String title,
    required String startDate,
    required String endDate,
  }) async {
    if (!_isDate(startDate) ||
        !_isDate(endDate) ||
        endDate.compareTo(startDate) < 0) {
      throw ArgumentError('بازه دوره مالی معتبر نیست.');
    }
    final overlap = await db.rawQuery('''
      SELECT id FROM fiscal_periods WHERE company_id=?
        AND NOT (end_date < ? OR start_date > ?)
    ''', [companyId, startDate, endDate]);
    if (overlap.isNotEmpty) {
      throw ArgumentError('دوره مالی با دوره موجود همپوشانی دارد.');
    }
    return db.insert('fiscal_periods', {
      'company_id': companyId,
      'title': title.trim(),
      'start_date': startDate,
      'end_date': endDate,
    });
  }

  Future<List<Map<String, Object?>>> fiscalPeriods(int companyId) =>
      db.query('fiscal_periods',
          where: 'company_id=?', whereArgs: [companyId], orderBy: 'start_date');

  Future<PeriodCloseResult> closeFiscalPeriod(
    int companyId,
    int periodId, {
    required String closedBy,
    String? notes,
  }) async {
    if (closedBy.trim().isEmpty)
      throw ArgumentError('بسته‌کننده دوره الزامی است.');
    return db.transaction((txn) async {
      final periods = await txn.query('fiscal_periods',
          where: 'id=? AND company_id=?',
          whereArgs: [periodId, companyId],
          limit: 1);
      if (periods.isEmpty) throw StateError('دوره مالی پیدا نشد.');
      final period = periods.single;
      if (period['status'] == 'CLOSED')
        throw StateError('دوره مالی قبلاً بسته شده است.');
      final start = period['start_date'] as String;
      final end = period['end_date'] as String;

      final drafts = await txn.rawQuery('''
        SELECT COUNT(*) AS c FROM journal_entries
        WHERE company_id=? AND status='DRAFT'
          AND entry_date BETWEEN ? AND ?
      ''', [companyId, start, end]);
      if ((drafts.first['c'] as int) > 0) {
        throw StateError('سند ناقص (پیش‌نویس) در دوره وجود دارد.');
      }
      final missing = await GlPoster.expectedPostings(txn, companyId);
      final unposted = missing.where((item) => !item.posted).toList();
      if (unposted.isNotEmpty) {
        throw StateError(
            '${unposted.length} سند عملیاتی بدون ثبت حسابداری در دوره است.');
      }

      final totals = await txn.rawQuery('''
        SELECT COUNT(DISTINCT e.id) AS c,
          COALESCE(SUM(l.debit_rial),0) AS d,
          COALESCE(SUM(l.credit_rial),0) AS cr
        FROM journal_entries e JOIN journal_lines l ON l.entry_id=e.id
        WHERE e.company_id=? AND e.status='POSTED'
          AND e.entry_date BETWEEN ? AND ?
      ''', [companyId, start, end]);
      final journalCount = totals.first['c'] as int;
      final debitTotal = totals.first['d'] as int;
      final creditTotal = totals.first['cr'] as int;
      if (debitTotal != creditTotal) {
        throw StateError('اسناد دوره متوازن نیستند.');
      }

      final balances = await txn.rawQuery('''
        SELECT a.id, a.code, a.account_type,
          COALESCE(SUM(l.debit_rial),0) AS debit,
          COALESCE(SUM(l.credit_rial),0) AS credit
        FROM journal_lines l
        JOIN journal_entries e ON e.id=l.entry_id AND e.status='POSTED'
        JOIN accounting_accounts a ON a.id=l.account_id
        WHERE e.company_id=? AND e.entry_date BETWEEN ? AND ?
        GROUP BY a.id
      ''', [companyId, start, end]);
      var revenue = 0;
      var expense = 0;
      final closingLines = <GlLine>[];
      for (final row in balances) {
        final type = row['account_type'] as String;
        final debit = row['debit'] as int;
        final credit = row['credit'] as int;
        if (type == 'REVENUE' && credit - debit > 0) {
          final amount = credit - debit;
          revenue += amount;
          closingLines.add(GlLine(row['code'] as String, debit: amount));
        } else if (type == 'EXPENSE' && debit - credit > 0) {
          final amount = debit - credit;
          expense += amount;
          closingLines.add(GlLine(row['code'] as String, credit: amount));
        }
      }
      final profit = revenue - expense;
      if (profit > 0) closingLines.add(GlLine('320101', credit: profit));
      if (profit < 0) closingLines.add(GlLine('320101', debit: -profit));
      var closingEntryId = 0;
      if (closingLines.isNotEmpty) {
        closingEntryId = await GlPoster.post(
          txn,
          companyId: companyId,
          entryDate: end,
          description: 'بستن دوره مالی ${period['title']}',
          sourceType: 'PERIOD_CLOSE',
          sourceId: periodId,
          idempotencyKey: 'CLOSE-$periodId',
          lines: closingLines,
          approvedBy: closedBy.trim(),
          allowClosedPeriod: true,
        );
      }

      await txn.insert('period_closings', {
        'period_id': periodId,
        'journal_count': journalCount,
        'debit_total_rial': debitTotal,
        'credit_total_rial': creditTotal,
        'closed_at': DateTime.now().toIso8601String(),
        'closed_by': closedBy.trim(),
        'notes': notes?.trim(),
      });
      await txn.update(
          'fiscal_periods',
          {
            'status': 'CLOSED',
            'closed_at': DateTime.now().toIso8601String(),
            'closed_by': closedBy.trim(),
            'notes': notes?.trim(),
          },
          where: 'id=? AND company_id=?',
          whereArgs: [periodId, companyId]);

      // Opening balances for the immediately following period, when defined.
      final nextDate = DateTime.parse(end)
          .add(const Duration(days: 1))
          .toIso8601String()
          .substring(0, 10);
      final next = await txn.query('fiscal_periods',
          columns: ['id'],
          where: 'company_id=? AND start_date=?',
          whereArgs: [companyId, nextDate],
          limit: 1);
      var written = 0;
      if (next.isNotEmpty) {
        final nextId = next.first['id'] as int;
        final cumulative = await txn.rawQuery('''
          SELECT l.account_id,
            COALESCE(SUM(l.debit_rial),0) AS d,
            COALESCE(SUM(l.credit_rial),0) AS c
          FROM journal_lines l
          JOIN journal_entries e ON e.id=l.entry_id AND e.status='POSTED'
          JOIN accounting_accounts a ON a.id=l.account_id
          WHERE e.company_id=? AND e.entry_date <= ?
            AND a.account_type IN ('ASSET','LIABILITY','EQUITY')
          GROUP BY l.account_id
        ''', [companyId, end]);
        for (final row in cumulative) {
          final net = (row['d'] as int) - (row['c'] as int);
          if (net == 0) continue;
          await txn.insert('fiscal_opening_balances', {
            'period_id': nextId,
            'account_id': row['account_id'] as int,
            'debit_rial': net > 0 ? net : 0,
            'credit_rial': net < 0 ? -net : 0,
          });
          written++;
        }
      }
      return PeriodCloseResult(
        periodId: periodId,
        journalCount: journalCount,
        debitTotalRial: debitTotal,
        creditTotalRial: creditTotal,
        closingEntryId: closingEntryId,
        openingBalancesWritten: written,
      );
    });
  }

  Future<List<Map<String, Object?>>> openingBalances(int periodId) async {
    return db.query('fiscal_opening_balances',
        where: 'period_id=?', whereArgs: [periodId], orderBy: 'account_id');
  }

  // ---------------------------------------------------------------------------
  // Inventory adjustments and valuation
  // ---------------------------------------------------------------------------

  Future<int> adjustInventory(
    int companyId, {
    required int contractId,
    required int warehouseId,
    required int itemId,
    required String adjustmentDate,
    required String direction,
    required int quantityMilli,
    required String reason,
    int unitCostRial = 0,
    String? actor,
  }) async {
    if (!_isDate(adjustmentDate))
      throw ArgumentError('تاریخ تعدیل معتبر نیست.');
    if (!const {'IN', 'OUT'}.contains(direction))
      throw ArgumentError('جهت تعدیل معتبر نیست.');
    if (quantityMilli <= 0) throw ArgumentError('مقدار تعدیل معتبر نیست.');
    if (unitCostRial < 0) throw ArgumentError('بهای واحد معتبر نیست.');
    return db.transaction((txn) async {
      final scope = await txn.rawQuery('''
        SELECT 1 FROM contracts c, warehouses w, inventory_items i
        WHERE c.id=? AND c.company_id=? AND w.id=? AND w.company_id=?
          AND i.id=? AND i.company_id=?
      ''', [contractId, companyId, warehouseId, companyId, itemId, companyId]);
      if (scope.isEmpty) throw StateError('قرارداد، انبار یا کالا معتبر نیست.');
      final id = await txn.insert('inventory_adjustments', {
        'company_id': companyId,
        'contract_id': contractId,
        'warehouse_id': warehouseId,
        'item_id': itemId,
        'adjustment_date': adjustmentDate,
        'direction': direction,
        'quantity_milli': quantityMilli,
        'unit_cost_rial': unitCostRial,
        'reason': reason.trim(),
        'actor': actor?.trim(),
      });
      await txn.insert('stock_movements', {
        'company_id': companyId,
        'contract_id': contractId,
        'warehouse_id': warehouseId,
        'item_id': itemId,
        'movement_date': adjustmentDate,
        'direction': direction,
        'quantity_milli': quantityMilli,
        'unit_cost_rial': unitCostRial,
        'reference_no': 'ADJ-$id',
        'memo': reason.trim(),
      });
      return id;
    });
  }

  /// Weighted-average valuation from immutable stock movements. Purchases are
  /// expensed through their purchase order document; this report values the
  /// on-hand quantity without inventing a second expense.
  Future<List<Map<String, Object?>>> inventoryValuation(int companyId) async {
    return db.rawQuery('''
      SELECT m.warehouse_id, m.item_id, i.name, i.unit, w.name AS warehouse,
        SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli
                 ELSE -m.quantity_milli END) AS balance_milli,
        CASE WHEN SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli
                 ELSE 0 END) > 0 THEN
          CAST(ROUND(SUM(CASE WHEN m.direction='IN'
            THEN m.quantity_milli * m.unit_cost_rial ELSE 0 END) * 1.0 /
            SUM(CASE WHEN m.direction='IN' THEN m.quantity_milli ELSE 0 END))
          AS INTEGER)
        ELSE 0 END AS avg_cost_rial
      FROM stock_movements m
      JOIN inventory_items i ON i.id=m.item_id
      JOIN warehouses w ON w.id=m.warehouse_id
      WHERE m.company_id=?
      GROUP BY m.warehouse_id, m.item_id
      ORDER BY w.name, i.name
    ''', [companyId]);
  }
}
