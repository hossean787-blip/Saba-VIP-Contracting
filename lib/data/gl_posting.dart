import 'package:sqflite/sqflite.dart';

import 'accounting_store.dart';

/// A single debit or credit line. Monetary values are integer RIAL.
class GlLine {
  const GlLine(this.accountCode, {this.debit = 0, this.credit = 0});

  final String accountCode;
  final int debit;
  final int credit;

  GlLine swapped() => GlLine(accountCode, debit: credit, credit: debit);
}

class GlPostingError extends StateError {
  GlPostingError(super.message);
}

class GlPostingRecord {
  const GlPostingRecord({
    required this.id,
    required this.entryNo,
    required this.entryDate,
    required this.description,
    required this.sourceType,
    required this.sourceId,
    this.idempotencyKey,
    this.reversalOf,
    this.debitRial = 0,
    this.creditRial = 0,
  });

  final int id;
  final int entryNo;
  final String entryDate;
  final String description;
  final String sourceType;
  final int? sourceId;
  final String? idempotencyKey;
  final int? reversalOf;
  final int debitRial;
  final int creditRial;
}

class GlReconciliationItem {
  const GlReconciliationItem({
    required this.idempotencyKey,
    required this.sourceType,
    required this.sourceId,
    required this.description,
    this.postedEntryId,
  });

  final String idempotencyKey;
  final String sourceType;
  final int sourceId;
  final String description;
  final int? postedEntryId;

  bool get posted => postedEntryId != null;
}

class GlReconciliationReport {
  const GlReconciliationReport({
    required this.totalOperationalRecords,
    required this.postedRecords,
    required this.missing,
    required this.orphanEntries,
    required this.debitTotalRial,
    required this.creditTotalRial,
    required this.balanced,
  });

  final int totalOperationalRecords;
  final int postedRecords;
  final List<GlReconciliationItem> missing;
  final List<GlPostingRecord> orphanEntries;
  final int debitTotalRial;
  final int creditTotalRial;
  final bool balanced;

  bool get isClean => missing.isEmpty && orphanEntries.isEmpty && balanced;
}

/// Atomic, idempotent double-entry posting used by every v16 financial module.
///
/// All methods take a [DatabaseExecutor] so the operational write and its
/// journal entry commit or roll back together in the caller's transaction.
class GlPoster {
  const GlPoster._();

  static Future<int> ensureChart(DatabaseExecutor txn, int companyId) async {
    final existing = await txn.query('accounting_accounts',
        columns: ['id', 'code'], where: 'company_id=?', whereArgs: [companyId]);
    final ids = {
      for (final row in existing) row['code'].toString(): row['id'] as int
    };
    for (final account in accountingChart) {
      if (ids.containsKey(account.code)) continue;
      final parentId = account.parent == null ? null : ids[account.parent!];
      ids[account.code] = await txn.insert('accounting_accounts', {
        'company_id': companyId,
        'code': account.code,
        'name': account.name,
        'level': account.levelCode,
        'parent_id': parentId,
        'account_type': account.typeCode,
        'is_active': 1,
      });
    }
    return ids.length;
  }

  static Future<Map<String, int>> accountIds(
      DatabaseExecutor txn, int companyId) async {
    final rows = await txn.query('accounting_accounts',
        columns: ['id', 'code'], where: 'company_id=?', whereArgs: [companyId]);
    return {for (final row in rows) row['code'].toString(): row['id'] as int};
  }

  /// Post a balanced entry. Re-posting the same [idempotencyKey] returns the
  /// existing entry id and creates nothing, which makes retries safe.
  static Future<int> post(
    DatabaseExecutor txn, {
    required int companyId,
    int? contractId,
    required String entryDate,
    required String description,
    required String sourceType,
    required int? sourceId,
    required String idempotencyKey,
    required List<GlLine> lines,
    String? approvedBy,
    bool allowClosedPeriod = false,
  }) async {
    if (entryDate.length < 10) {
      throw GlPostingError('تاریخ سند معتبر نیست.');
    }
    if (idempotencyKey.trim().length < 3) {
      throw GlPostingError('شناسه یکتای سند الزامی است.');
    }
    if (description.trim().length < 3) {
      throw GlPostingError('شرح سند الزامی است.');
    }
    final existing = await txn.query('journal_entries',
        columns: ['id'],
        where: 'company_id=? AND idempotency_key=?',
        whereArgs: [companyId, idempotencyKey.trim()],
        limit: 1);
    if (existing.isNotEmpty) return existing.first['id'] as int;
    if (sourceId != null) {
      // A fully reversed entry is closed history; a revised document may post
      // a new entry for the same source without duplicating an active one.
      final duplicate = await txn.query('journal_entries',
          columns: ['id'],
          where: 'source_type=? AND source_id=? AND reversal_of IS NULL '
              'AND NOT EXISTS (SELECT 1 FROM journal_entries r '
              'WHERE r.reversal_of=journal_entries.id)',
          whereArgs: [sourceType, sourceId],
          limit: 1);
      if (duplicate.isNotEmpty) return duplicate.first['id'] as int;
    }
    if (!allowClosedPeriod) {
      final closed = await txn.query('fiscal_periods',
          columns: ['id'],
          where:
              "company_id=? AND status='CLOSED' AND ? BETWEEN start_date AND end_date",
          whereArgs: [companyId, entryDate.substring(0, 10)],
          limit: 1);
      if (closed.isNotEmpty) {
        throw GlPostingError('دوره مالی بسته است و ثبت سند جدید مجاز نیست.');
      }
    }
    final effective = [
      for (final line in lines)
        if (line.debit > 0 || line.credit > 0) line
    ];
    var debitTotal = 0;
    var creditTotal = 0;
    for (final line in effective) {
      if (line.debit < 0 || line.credit < 0) {
        throw GlPostingError('مبلغ منفی در سند مجاز نیست.');
      }
      if (line.debit > 0 && line.credit > 0) {
        throw GlPostingError('هر ردیف فقط بدهکار یا بستانکار است.');
      }
      debitTotal += line.debit;
      creditTotal += line.credit;
    }
    if (debitTotal <= 0 || debitTotal != creditTotal) {
      throw GlPostingError('سند متوازن نیست: $description');
    }
    await ensureChart(txn, companyId);
    final ids = await accountIds(txn, companyId);
    final maxRow = await txn.rawQuery(
        'SELECT COALESCE(MAX(entry_no),0) AS n FROM journal_entries '
        'WHERE company_id=?',
        [companyId]);
    final entryNo = ((maxRow.first['n'] as int?) ?? 0) + 1;
    final entryId = await txn.insert('journal_entries', {
      'company_id': companyId,
      'contract_id': contractId,
      'entry_no': entryNo,
      'entry_date': entryDate.substring(0, 10),
      'description': description.trim(),
      'source_type': sourceType,
      'source_id': sourceId,
      'idempotency_key': idempotencyKey.trim(),
      'approved_by': approvedBy?.trim(),
      'approved_at': (approvedBy ?? '').trim().isEmpty
          ? null
          : DateTime.now().toIso8601String(),
      'status': 'DRAFT',
    });
    for (final line in effective) {
      final accountId = ids[line.accountCode];
      if (accountId == null) {
        throw GlPostingError('حساب ${line.accountCode} در کدینگ نیست.');
      }
      await txn.insert('journal_lines', {
        'entry_id': entryId,
        'account_id': accountId,
        'debit_rial': line.debit,
        'credit_rial': line.credit,
        'description': description.trim(),
      });
    }
    // The balance trigger validates the sums when the status becomes POSTED.
    await txn.update('journal_entries', {'status': 'POSTED'},
        where: 'id=?', whereArgs: [entryId]);
    return entryId;
  }

  /// Reverse a posted entry by creating an opposing entry. The original entry
  /// is never edited or deleted, preserving the audit trail.
  static Future<int> reverse(
    DatabaseExecutor txn, {
    required int companyId,
    required int entryId,
    required String entryDate,
    required String reason,
    String? approvedBy,
  }) async {
    final rows = await txn.query('journal_entries',
        where: 'id=? AND company_id=? AND status=?',
        whereArgs: [entryId, companyId, 'POSTED'],
        limit: 1);
    if (rows.isEmpty) throw GlPostingError('سند ثبت‌شده برای اصلاح پیدا نشد.');
    final entry = rows.single;
    final already = await txn.query('journal_entries',
        columns: ['id'],
        where: 'company_id=? AND reversal_of=?',
        whereArgs: [companyId, entryId],
        limit: 1);
    if (already.isNotEmpty) return already.first['id'] as int;
    final lineRows = await txn.query('journal_lines',
        where: 'entry_id=?', whereArgs: [entryId], orderBy: 'id');
    if (lineRows.isEmpty) throw GlPostingError('ردیف‌های سند پیدا نشد.');
    final accounts = await accountIds(txn, companyId);
    final byId = {for (final e in accounts.entries) e.value: e.key};
    final reversed = [
      for (final row in lineRows)
        GlLine(
          byId[row['account_id'] as int]!,
          debit: row['credit_rial'] as int,
          credit: row['debit_rial'] as int,
        ),
    ];
    final total = reversed.fold<int>(0, (sum, line) => sum + line.debit);
    await ensureChart(txn, companyId);
    final ids = await accountIds(txn, companyId);
    final maxRow = await txn.rawQuery(
        'SELECT COALESCE(MAX(entry_no),0) AS n FROM journal_entries '
        'WHERE company_id=?',
        [companyId]);
    final entryNo = ((maxRow.first['n'] as int?) ?? 0) + 1;
    final newId = await txn.insert('journal_entries', {
      'company_id': companyId,
      'contract_id': entry['contract_id'],
      'entry_no': entryNo,
      'entry_date': entryDate.substring(0, 10),
      'description': 'اصلاح معکوس سند ${entry['entry_no']} — ${reason.trim()}',
      'source_type': 'REVERSAL',
      'source_id': null,
      'idempotency_key': 'REV:$entryId',
      'reversal_of': entryId,
      'approved_by': approvedBy?.trim(),
      'approved_at': (approvedBy ?? '').trim().isEmpty
          ? null
          : DateTime.now().toIso8601String(),
      'status': 'DRAFT',
    });
    for (final line in reversed) {
      await txn.insert('journal_lines', {
        'entry_id': newId,
        'account_id': ids[line.accountCode],
        'debit_rial': line.debit,
        'credit_rial': line.credit,
        'description': 'اصلاح معکوس سند ${entry['entry_no']}',
      });
    }
    await txn.update('journal_entries', {'status': 'POSTED'},
        where: 'id=?', whereArgs: [newId]);
    if (total <= 0) throw GlPostingError('سند اصلاحی نامعتبر است.');
    return newId;
  }

  /// Every operational financial document that must appear in the ledger.
  /// Posting is idempotent, so reconciliation can safely re-run it.
  static Future<List<GlReconciliationItem>> expectedPostings(
      DatabaseExecutor txn, int companyId) async {
    final items = <GlReconciliationItem>[];

    Future<void> addExists({
      required String key,
      required String sourceType,
      required int sourceId,
      required String description,
    }) async {
      final rows = await txn.query('journal_entries',
          columns: ['id'],
          where: 'company_id=? AND idempotency_key=?',
          whereArgs: [companyId, key],
          limit: 1);
      items.add(GlReconciliationItem(
        idempotencyKey: key,
        sourceType: sourceType,
        sourceId: sourceId,
        description: description,
        postedEntryId: rows.isEmpty ? null : rows.first['id'] as int,
      ));
    }

    // Legacy documents may carry a revision chain, so existence is decided by
    // an active (unreversed) entry for the source, not by one fixed key.
    Future<void> addBySource({
      required String sourceType,
      required int sourceId,
      required String description,
    }) async {
      final rows = await txn.query('journal_entries',
          columns: ['id'],
          where: 'company_id=? AND source_type=? AND source_id=? '
              'AND reversal_of IS NULL AND NOT EXISTS '
              '(SELECT 1 FROM journal_entries r '
              'WHERE r.reversal_of=journal_entries.id)',
          whereArgs: [companyId, sourceType, sourceId],
          limit: 1);
      items.add(GlReconciliationItem(
        idempotencyKey: 'LEGACY-$sourceType-$sourceId',
        sourceType: sourceType,
        sourceId: sourceId,
        description: description,
        postedEntryId: rows.isEmpty ? null : rows.first['id'] as int,
      ));
    }

    final certificates = await txn.rawQuery('''
      SELECT id, certificate_no, debt_rial, paid_rial, issue_date
      FROM insurance_certificates
      WHERE company_id=? AND verification_status='VERIFIED'
      ORDER BY id
    ''', [companyId]);
    for (final row in certificates) {
      await addExists(
        key: 'INS-CERT-${row['id']}',
        sourceType: 'INSURANCE_CERTIFICATE',
        sourceId: row['id'] as int,
        description: 'مفاصاحساب ${row['certificate_no']}',
      );
    }

    final payrolls = await txn.rawQuery('''
      SELECT id, period FROM payroll_runs
      WHERE company_id=? AND status='APPROVED' ORDER BY id
    ''', [companyId]);
    for (final row in payrolls) {
      await addExists(
        key: 'PAYROLL-${row['id']}',
        sourceType: 'PAYROLL',
        sourceId: row['id'] as int,
        description: 'لیست حقوق ${row['period']}',
      );
    }

    final releases = await txn.rawQuery('''
      SELECT r.id, r.release_date, r.amount_rial, r.retention_id
      FROM retention_releases r
      JOIN contract_retentions c ON c.id=r.retention_id
      WHERE c.company_id=? ORDER BY r.id
    ''', [companyId]);
    for (final row in releases) {
      await addExists(
        key: 'RETREL-${row['id']}',
        sourceType: 'RETENTION_RELEASE',
        sourceId: row['id'] as int,
        description: 'آزادسازی سپرده #${row['retention_id']}',
      );
    }

    final finals = await txn.rawQuery('''
      SELECT id, statement_no FROM final_statements
      WHERE company_id=? AND status='APPROVED' ORDER BY id
    ''', [companyId]);
    for (final row in finals) {
      await addExists(
        key: 'FINSTM-${row['id']}',
        sourceType: 'FINAL_STATEMENT',
        sourceId: row['id'] as int,
        description: 'صورت‌وضعیت قطعی ${row['statement_no']}',
      );
    }

    final invoices = await txn.rawQuery('''
      SELECT id, invoice_no FROM sales_invoices
      WHERE company_id=? AND status='APPROVED' ORDER BY id
    ''', [companyId]);
    for (final row in invoices) {
      await addExists(
        key: 'SINV-${row['id']}',
        sourceType: 'SALES_INVOICE',
        sourceId: row['id'] as int,
        description: 'فاکتور فروش ${row['invoice_no']}',
      );
    }

    final receipts = await txn.rawQuery('''
      SELECT id, amount_rial FROM customer_receipts
      WHERE company_id=? ORDER BY id
    ''', [companyId]);
    for (final row in receipts) {
      await addExists(
        key: 'CRCPT-${row['id']}',
        sourceType: 'CUSTOMER_RECEIPT',
        sourceId: row['id'] as int,
        description: 'دریافت از مشتری #${row['id']}',
      );
    }

    final returns = await txn.rawQuery('''
      SELECT id, return_no FROM sales_returns
      WHERE company_id=? AND status='APPROVED' ORDER BY id
    ''', [companyId]);
    for (final row in returns) {
      await addExists(
        key: 'SRET-${row['id']}',
        sourceType: 'SALES_RETURN',
        sourceId: row['id'] as int,
        description: 'برگشت از فروش ${row['return_no']}',
      );
    }

    final depreciations = await txn.rawQuery('''
      SELECT d.id, d.asset_id, d.period, a.company_id
      FROM asset_depreciation d JOIN fixed_assets a ON a.id=d.asset_id
      WHERE a.company_id=? ORDER BY d.id
    ''', [companyId]);
    for (final row in depreciations) {
      await addExists(
        key: 'DEPR-${row['id']}',
        sourceType: 'ASSET_DEPRECIATION',
        sourceId: row['id'] as int,
        description: 'استهلاک دارایی #${row['asset_id']} ${row['period']}',
      );
    }

    // The four original project documents are equally part of the ledger.
    final expenses = await txn.rawQuery('''
      SELECT e.id, e.category FROM expenses e
      JOIN contracts c ON c.id=e.contract_id
      WHERE c.company_id=? ORDER BY e.id
    ''', [companyId]);
    for (final row in expenses) {
      await addBySource(
        sourceType: 'EXPENSE',
        sourceId: row['id'] as int,
        description: 'شناسایی هزینه — ${row['category']}',
      );
    }

    final payments = await txn.rawQuery('''
      SELECT p.id FROM payments p
      JOIN contracts c ON c.id=p.contract_id
      WHERE c.company_id=? ORDER BY p.id
    ''', [companyId]);
    for (final row in payments) {
      await addBySource(
        sourceType: 'PAYMENT',
        sourceId: row['id'] as int,
        description: 'پرداخت شماره ${row['id']}',
      );
    }

    final projectReceipts = await txn.rawQuery('''
      SELECT r.id FROM receipts r
      JOIN contracts c ON c.id=r.contract_id
      WHERE c.company_id=? ORDER BY r.id
    ''', [companyId]);
    for (final row in projectReceipts) {
      await addBySource(
        sourceType: 'RECEIPT',
        sourceId: row['id'] as int,
        description: 'دریافت شماره ${row['id']}',
      );
    }

    final statements = await txn.rawQuery('''
      SELECT s.id, s.statement_no FROM statements s
      JOIN contracts c ON c.id=s.contract_id
      WHERE c.company_id=? AND s.status='APPROVED' ORDER BY s.id
    ''', [companyId]);
    for (final row in statements) {
      await addBySource(
        sourceType: 'STATEMENT',
        sourceId: row['id'] as int,
        description: 'صورت‌وضعیت ${row['statement_no']}',
      );
    }

    return items;
  }

  /// Post any missing operational entry. Used by the "rebuild ledger" tool and
  /// by reconciliation, inside a single transaction.
  static Future<int> rebuildMissingPostings(
      DatabaseExecutor txn, int companyId) async {
    final items = await expectedPostings(txn, companyId);
    var created = 0;
    for (final item in items) {
      if (item.posted) continue;
      final ok = await _postOperational(
          txn, companyId, item.sourceType, item.sourceId, item.idempotencyKey);
      if (ok) created++;
    }
    return created;
  }

  /// Unique idempotency key for the next revision of a legacy document.
  static Future<String> legacyRevisionKey(
      DatabaseExecutor txn, String sourceType, int sourceId) async {
    final rows = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM journal_entries '
        'WHERE source_type=? AND source_id=?',
        [sourceType, sourceId]);
    final count = rows.first['c'] as int;
    return count == 0
        ? 'LEGACY-$sourceType-$sourceId'
        : 'LEGACY-$sourceType-$sourceId-R$count';
  }

  /// Post the current state of an original project document (expense, payment,
  /// receipt or approved statement) inside the caller's transaction.
  /// Returns null when the document has no monetary effect.
  static Future<int?> postLegacyDocument(
    DatabaseExecutor txn, {
    required int companyId,
    required String sourceType,
    required int sourceId,
  }) async {
    switch (sourceType) {
      case 'EXPENSE':
        return _postLegacyExpense(txn, companyId, sourceId);
      case 'PAYMENT':
        return _postLegacyPayment(txn, companyId, sourceId);
      case 'RECEIPT':
        return _postLegacyReceipt(txn, companyId, sourceId);
      case 'STATEMENT':
        return _postLegacyStatement(txn, companyId, sourceId);
      default:
        throw GlPostingError('نوع سند عملیاتی $sourceType پشتیبانی نمی‌شود.');
    }
  }

  static Future<int?> _postLegacyExpense(
      DatabaseExecutor txn, int companyId, int expenseId) async {
    final rows = await txn.rawQuery('''
      SELECT e.id, e.contract_id, e.expense_date, e.amount_rial, e.category
      FROM expenses e JOIN contracts c ON c.id=e.contract_id
      WHERE e.id=? AND c.company_id=?
    ''', [expenseId, companyId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return null;
    final key = await legacyRevisionKey(txn, 'EXPENSE', expenseId);
    return post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['expense_date'].toString(),
      description: 'شناسایی هزینه — ${row['category']}',
      sourceType: 'EXPENSE',
      sourceId: expenseId,
      idempotencyKey: key,
      lines: [
        GlLine('510101', debit: amount),
        GlLine('210101', credit: amount),
      ],
    );
  }

  static Future<int?> _postLegacyPayment(
      DatabaseExecutor txn, int companyId, int paymentId) async {
    final rows = await txn.rawQuery('''
      SELECT p.id, p.contract_id, p.payment_date, p.amount_rial,
        p.payment_method,
        COALESCE((SELECT SUM(a.amount_rial)
          FROM expense_payment_allocations a
          WHERE a.payment_id=p.id),0) AS allocated_rial
      FROM payments p JOIN contracts c ON c.id=p.contract_id
      WHERE p.id=? AND c.company_id=?
    ''', [paymentId, companyId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return null;
    final rawAllocated = row['allocated_rial'] as int;
    final allocated = rawAllocated > amount ? amount : rawAllocated;
    final advance = amount - allocated;
    final key = await legacyRevisionKey(txn, 'PAYMENT', paymentId);
    return post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['payment_date'].toString(),
      description: advance == 0
          ? 'تسویه بدهی تأمین‌کننده یا پیمانکار جزء'
          : allocated == 0
              ? 'پیش‌پرداخت مستقل به تأمین‌کننده'
              : 'پرداخت تأمین‌کننده با بخشی پیش‌پرداخت',
      sourceType: 'PAYMENT',
      sourceId: paymentId,
      idempotencyKey: key,
      lines: [
        if (allocated > 0) GlLine('210101', debit: allocated),
        if (advance > 0) GlLine('115001', debit: advance),
        GlLine(settlementAccount(row['payment_method']?.toString()),
            credit: amount),
      ],
    );
  }

  static Future<int?> _postLegacyReceipt(
      DatabaseExecutor txn, int companyId, int receiptId) async {
    final rows = await txn.rawQuery('''
      SELECT r.id, r.contract_id, r.receipt_date, r.amount_rial,
        r.payment_method
      FROM receipts r JOIN contracts c ON c.id=r.contract_id
      WHERE r.id=? AND c.company_id=?
    ''', [receiptId, companyId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return null;
    final key = await legacyRevisionKey(txn, 'RECEIPT', receiptId);
    return post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['receipt_date'].toString(),
      description: 'دریافت وجه از کارفرما',
      sourceType: 'RECEIPT',
      sourceId: receiptId,
      idempotencyKey: key,
      lines: [
        GlLine(settlementAccount(row['payment_method']?.toString()),
            debit: amount),
        GlLine('120101', credit: amount),
      ],
    );
  }

  static Future<int?> _postLegacyStatement(
      DatabaseExecutor txn, int companyId, int statementId) async {
    final rows = await txn.rawQuery('''
      SELECT s.id, s.contract_id, s.statement_date, s.statement_no,
        s.gross_rial, s.vat_rial, s.deductions_rial, s.status
      FROM statements s JOIN contracts c ON c.id=s.contract_id
      WHERE s.id=? AND c.company_id=?
    ''', [statementId, companyId]);
    if (rows.isEmpty) return null;
    final row = rows.single;
    if (row['status'] != 'APPROVED') return null;
    final gross = row['gross_rial'] as int;
    final vat = (row['vat_rial'] as int?) ?? 0;
    final deductions = (row['deductions_rial'] as int?) ?? 0;
    final net = gross + vat - deductions;
    if (gross + vat <= 0) return null;
    if (net < 0) throw GlPostingError('مانده صورت‌وضعیت منفی است.');
    final key = await legacyRevisionKey(txn, 'STATEMENT', statementId);
    return post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['statement_date'].toString(),
      description: 'شناسایی درآمد صورت‌وضعیت ${row['statement_no']} (تأییدشده)',
      sourceType: 'STATEMENT',
      sourceId: statementId,
      idempotencyKey: key,
      lines: [
        if (net > 0) GlLine('120101', debit: net),
        if (deductions > 0) GlLine('130101', debit: deductions),
        GlLine('410101', credit: gross),
        if (vat > 0) GlLine('220101', credit: vat),
      ],
    );
  }

  static Future<bool> _postOperational(DatabaseExecutor txn, int companyId,
      String sourceType, int sourceId, String key) async {
    switch (sourceType) {
      case 'EXPENSE':
      case 'PAYMENT':
      case 'RECEIPT':
      case 'STATEMENT':
        return await postLegacyDocument(txn,
                companyId: companyId,
                sourceType: sourceType,
                sourceId: sourceId) !=
            null;
      case 'INSURANCE_CERTIFICATE':
        return postInsuranceCertificate(txn,
            companyId: companyId, certificateId: sourceId);
      case 'PAYROLL':
        return postPayrollRun(txn, companyId: companyId, runId: sourceId);
      case 'RETENTION_RELEASE':
        return postRetentionRelease(txn,
            companyId: companyId, releaseId: sourceId);
      case 'FINAL_STATEMENT':
        return postFinalStatement(txn,
            companyId: companyId, statementId: sourceId);
      case 'SALES_INVOICE':
        return postSalesInvoice(txn, companyId: companyId, invoiceId: sourceId);
      case 'CUSTOMER_RECEIPT':
        return postCustomerReceipt(txn,
            companyId: companyId, receiptId: sourceId);
      case 'SALES_RETURN':
        return postSalesReturn(txn, companyId: companyId, returnId: sourceId);
      case 'ASSET_DEPRECIATION':
        return postDepreciation(txn,
            companyId: companyId, depreciationId: sourceId);
      default:
        return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Module postings. Each returns the journal entry id, or 0 when the document
  // has no monetary effect.
  // ---------------------------------------------------------------------------

  static Future<bool> postInsuranceCertificate(
    DatabaseExecutor txn, {
    required int companyId,
    required int certificateId,
  }) async {
    final rows = await txn.query('insurance_certificates',
        where: 'id=? AND company_id=?',
        whereArgs: [certificateId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final row = rows.single;
    if (row['verification_status'] != 'VERIFIED') return false;
    final debt = (row['debt_rial'] as int?) ?? 0;
    final paid = (row['paid_rial'] as int?) ?? 0;
    final issueDate = row['issue_date'].toString();
    final lines = <GlLine>[
      if (debt > 0) GlLine('510301', debit: debt),
      if (debt > 0) GlLine('220201', credit: debt),
      if (paid > 0) GlLine('220201', debit: paid),
      if (paid > 0) GlLine('110201', credit: paid),
    ];
    if (lines.isEmpty) return false;
    await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int?,
      entryDate: issueDate,
      description: 'مفاصاحساب تأمین اجتماعی ${row['certificate_no']}',
      sourceType: 'INSURANCE_CERTIFICATE',
      sourceId: certificateId,
      idempotencyKey: 'INS-CERT-$certificateId',
      lines: lines,
    );
    return true;
  }

  static Future<bool> postPayrollRun(
    DatabaseExecutor txn, {
    required int companyId,
    required int runId,
  }) async {
    final runs = await txn.query('payroll_runs',
        where: 'id=? AND company_id=?',
        whereArgs: [runId, companyId],
        limit: 1);
    if (runs.isEmpty) return false;
    final run = runs.single;
    if (run['status'] != 'APPROVED') return false;
    final lines =
        await txn.query('payroll_lines', where: 'run_id=?', whereArgs: [runId]);
    if (lines.isEmpty) return false;
    var gross = 0;
    var insurance = 0;
    var tax = 0;
    var other = 0;
    var net = 0;
    for (final line in lines) {
      gross += (line['gross_rial'] as int?) ?? 0;
      insurance += (line['insurance_employee_rial'] as int?) ?? 0;
      tax += (line['tax_rial'] as int?) ?? 0;
      other += (line['other_deductions_rial'] as int?) ?? 0;
      net += (line['net_rial'] as int?) ?? 0;
    }
    if (gross <= 0) return false;
    if (gross != net + insurance + tax + other) {
      throw GlPostingError('جمع لیست حقوق با ردیف‌ها نمی‌خواند.');
    }
    await post(
      txn,
      companyId: companyId,
      entryDate: '${run['period']}-28',
      description: 'حقوق و دستمزد دوره ${run['period']}',
      sourceType: 'PAYROLL',
      sourceId: runId,
      idempotencyKey: 'PAYROLL-$runId',
      approvedBy: run['approved_by'] as String?,
      lines: [
        GlLine('510201', debit: gross),
        if (net > 0) GlLine('210201', credit: net),
        if (insurance > 0) GlLine('220201', credit: insurance),
        if (tax > 0) GlLine('210301', credit: tax),
        if (other > 0) GlLine('210201', credit: other),
      ],
    );
    return true;
  }

  static Future<bool> postRetentionRelease(
    DatabaseExecutor txn, {
    required int companyId,
    required int releaseId,
  }) async {
    final rows = await txn.rawQuery('''
      SELECT r.id, r.release_date, r.amount_rial, c.contract_id, c.kind
      FROM retention_releases r
      JOIN contract_retentions c ON c.id=r.retention_id
      WHERE r.id=? AND c.company_id=?
    ''', [releaseId, companyId]);
    if (rows.isEmpty) return false;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return false;
    await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['release_date'].toString(),
      description: 'آزادسازی سپرده ${row['kind']}',
      sourceType: 'RETENTION_RELEASE',
      sourceId: releaseId,
      idempotencyKey: 'RETREL-$releaseId',
      lines: [
        GlLine('110201', debit: amount),
        GlLine('130101', credit: amount),
      ],
    );
    return true;
  }

  static Future<bool> postFinalStatement(
    DatabaseExecutor txn, {
    required int companyId,
    required int statementId,
  }) async {
    final rows = await txn.query('final_statements',
        where: 'id=? AND company_id=?',
        whereArgs: [statementId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final row = rows.single;
    if (row['status'] != 'APPROVED') return false;
    final gross = row['gross_rial'] as int;
    final variations = (row['variations_rial'] as int?) ?? 0;
    final deductions = (row['deductions_rial'] as int?) ?? 0;
    final net = row['net_payable_rial'] as int;
    if (gross + variations <= 0) return false;
    if (net < 0) throw GlPostingError('مانده صورت‌وضعیت قطعی منفی است.');
    await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int,
      entryDate: row['statement_date'].toString(),
      description: 'صورت‌وضعیت قطعی ${row['statement_no']}',
      sourceType: 'FINAL_STATEMENT',
      sourceId: statementId,
      idempotencyKey: 'FINSTM-$statementId',
      approvedBy: row['approved_by'] as String?,
      lines: [
        if (net > 0) GlLine('120101', debit: net),
        if (deductions > 0) GlLine('130101', debit: deductions),
        GlLine('410101', credit: gross + variations),
      ],
    );
    return true;
  }

  static Future<bool> postSalesInvoice(
    DatabaseExecutor txn, {
    required int companyId,
    required int invoiceId,
  }) async {
    final rows = await txn.query('sales_invoices',
        where: 'id=? AND company_id=?',
        whereArgs: [invoiceId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final row = rows.single;
    if (row['status'] != 'APPROVED') return false;
    final total = row['total_rial'] as int;
    final subtotal = row['subtotal_rial'] as int;
    final vat = row['vat_rial'] as int;
    if (total <= 0) return false;
    if (subtotal + vat != total) {
      throw GlPostingError('جمع فاکتور فروش با ردیف‌ها نمی‌خواند.');
    }
    await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int?,
      entryDate: row['invoice_date'].toString(),
      description: 'فاکتور فروش ${row['invoice_no']}',
      sourceType: 'SALES_INVOICE',
      sourceId: invoiceId,
      idempotencyKey: 'SINV-$invoiceId',
      approvedBy: row['approved_by'] as String?,
      lines: [
        GlLine('120201', debit: total),
        GlLine('410201', credit: subtotal),
        if (vat > 0) GlLine('220301', credit: vat),
      ],
    );
    return true;
  }

  static Future<bool> postCustomerReceipt(
    DatabaseExecutor txn, {
    required int companyId,
    required int receiptId,
  }) async {
    final rows = await txn.query('customer_receipts',
        where: 'id=? AND company_id=?',
        whereArgs: [receiptId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return false;
    final method = row['payment_method']?.toString();
    final debitAccount = switch (method) {
      'CASH' => '110101',
      'CHECK' => '110301',
      _ => '110201',
    };
    await post(
      txn,
      companyId: companyId,
      entryDate: row['receipt_date'].toString(),
      description: 'دریافت از مشتری #${row['customer_id']}',
      sourceType: 'CUSTOMER_RECEIPT',
      sourceId: receiptId,
      idempotencyKey: 'CRCPT-$receiptId',
      lines: [
        GlLine(debitAccount, debit: amount),
        GlLine('120201', credit: amount),
      ],
    );
    return true;
  }

  static Future<bool> postSalesReturn(
    DatabaseExecutor txn, {
    required int companyId,
    required int returnId,
  }) async {
    final rows = await txn.query('sales_returns',
        where: 'id=? AND company_id=?',
        whereArgs: [returnId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final row = rows.single;
    if (row['status'] != 'APPROVED') return false;
    final amount = row['amount_rial'] as int;
    final vat = (row['vat_rial'] as int?) ?? 0;
    if (amount <= 0) return false;
    await post(
      txn,
      companyId: companyId,
      entryDate: row['return_date'].toString(),
      description: 'برگشت از فروش ${row['return_no']}',
      sourceType: 'SALES_RETURN',
      sourceId: returnId,
      idempotencyKey: 'SRET-$returnId',
      lines: [
        GlLine('410201', debit: amount),
        if (vat > 0) GlLine('220301', debit: vat),
        GlLine('120201', credit: amount + vat),
      ],
    );
    return true;
  }

  static Future<bool> postAssetAcquisition(
    DatabaseExecutor txn, {
    required int companyId,
    required int assetId,
    required String entryDate,
    required String description,
    String? approvedBy,
  }) async {
    final rows = await txn.query('fixed_assets',
        columns: ['cost_rial'],
        where: 'id=? AND company_id=?',
        whereArgs: [assetId, companyId],
        limit: 1);
    if (rows.isEmpty) return false;
    final cost = rows.single['cost_rial'] as int;
    if (cost <= 0) return false;
    await post(
      txn,
      companyId: companyId,
      entryDate: entryDate,
      description: description,
      sourceType: 'ASSET_ACQUISITION',
      sourceId: assetId,
      idempotencyKey: 'ASSET-$assetId',
      approvedBy: approvedBy,
      lines: [
        GlLine('140101', debit: cost),
        GlLine('110201', credit: cost),
      ],
    );
    return true;
  }

  static Future<bool> postDepreciation(
    DatabaseExecutor txn, {
    required int companyId,
    required int depreciationId,
  }) async {
    final rows = await txn.rawQuery('''
      SELECT d.id, d.period, d.amount_rial, a.id AS asset_id, a.contract_id
      FROM asset_depreciation d JOIN fixed_assets a ON a.id=d.asset_id
      WHERE d.id=? AND a.company_id=?
    ''', [depreciationId, companyId]);
    if (rows.isEmpty) return false;
    final row = rows.single;
    final amount = row['amount_rial'] as int;
    if (amount <= 0) return false;
    final entryId = await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int?,
      entryDate: '${row['period']}-28',
      description: 'استهلاک دارایی #${row['asset_id']}',
      sourceType: 'ASSET_DEPRECIATION',
      sourceId: depreciationId,
      idempotencyKey: 'DEPR-$depreciationId',
      lines: [
        GlLine('510401', debit: amount),
        GlLine('140201', credit: amount),
      ],
    );
    await txn.update('asset_depreciation', {'entry_id': entryId},
        where: 'id=?', whereArgs: [depreciationId]);
    return true;
  }

  static Future<bool> postAssetDisposal(
    DatabaseExecutor txn, {
    required int companyId,
    required int assetId,
  }) async {
    final rows = await txn.rawQuery('''
      SELECT d.id, d.disposal_date, d.proceeds_rial, a.cost_rial,
        a.contract_id,
        COALESCE((SELECT SUM(amount_rial) FROM asset_depreciation
          WHERE asset_id=a.id),0) AS accumulated
      FROM asset_disposals d JOIN fixed_assets a ON a.id=d.asset_id
      WHERE d.asset_id=? AND a.company_id=?
    ''', [assetId, companyId]);
    if (rows.isEmpty) return false;
    final row = rows.single;
    final cost = row['cost_rial'] as int;
    final accumulated = row['accumulated'] as int;
    final proceeds = row['proceeds_rial'] as int;
    final bookValue = cost - accumulated;
    final gain = proceeds - bookValue;
    if (cost <= 0) return false;
    await post(
      txn,
      companyId: companyId,
      contractId: row['contract_id'] as int?,
      entryDate: row['disposal_date'].toString(),
      description: 'واگذاری دارایی ثابت #$assetId',
      sourceType: 'ASSET_DISPOSAL',
      sourceId: row['id'] as int,
      idempotencyKey: 'DISPOSAL-$assetId',
      lines: [
        if (proceeds > 0) GlLine('110201', debit: proceeds),
        if (accumulated > 0) GlLine('140201', debit: accumulated),
        GlLine('140101', credit: cost),
        if (gain > 0) GlLine('410301', credit: gain),
        if (gain < 0) GlLine('510501', debit: -gain),
      ],
    );
    return true;
  }
}
