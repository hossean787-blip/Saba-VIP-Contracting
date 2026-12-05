import 'package:sqflite/sqflite.dart';
import '../accounting/accounting_model.dart';
import 'gl_posting.dart';
import 'offline_store.dart';

class _SeedAccount {
  const _SeedAccount(this.code, this.name, this.level, this.type, this.parent);
  final String code;
  final String name;
  final AccountLevel level;
  final AccountType type;
  final String? parent;
}

/// Public view of a chart-of-accounts seed row, shared with the atomic poster.
class AccountingChartAccount {
  const AccountingChartAccount({
    required this.code,
    required this.name,
    required this.levelCode,
    required this.typeCode,
    this.parent,
  });

  final String code;
  final String name;
  final String levelCode;
  final String typeCode;
  final String? parent;
}

const _chart = <_SeedAccount>[
  _SeedAccount(
      '1000', 'دارایی‌ها', AccountLevel.group, AccountType.asset, null),
  _SeedAccount('1100', 'موجودی نقد و بانک', AccountLevel.collective,
      AccountType.asset, '1000'),
  _SeedAccount('1101', 'صندوق', AccountLevel.ledger, AccountType.asset, '1100'),
  _SeedAccount(
      '110101', 'صندوق مرکزی', AccountLevel.detail, AccountType.asset, '1101'),
  _SeedAccount(
      '1102', 'حساب‌های بانکی', AccountLevel.ledger, AccountType.asset, '1100'),
  _SeedAccount('110201', 'حساب بانکی اصلی', AccountLevel.detail,
      AccountType.asset, '1102'),
  _SeedAccount(
      '1103', 'چک‌های دریافتی', AccountLevel.ledger, AccountType.asset, '1100'),
  _SeedAccount('110301', 'چک‌های در جریان وصول', AccountLevel.detail,
      AccountType.asset, '1103'),
  _SeedAccount('1150', 'پیش‌پرداخت و علی‌الحساب تأمین‌کنندگان',
      AccountLevel.collective, AccountType.asset, '1000'),
  _SeedAccount('115001', 'پیش‌پرداخت به تأمین‌کنندگان', AccountLevel.detail,
      AccountType.asset, '1150'),
  _SeedAccount('1200', 'حساب‌های دریافتنی', AccountLevel.collective,
      AccountType.asset, '1000'),
  _SeedAccount('1201', 'مطالبات از کارفرما', AccountLevel.ledger,
      AccountType.asset, '1200'),
  _SeedAccount('120101', 'صورت‌وضعیت‌های تأییدشده', AccountLevel.detail,
      AccountType.asset, '1201'),
  _SeedAccount('1300', 'سپرده‌ها و کسورات', AccountLevel.collective,
      AccountType.asset, '1000'),
  _SeedAccount('1301', 'سپرده حسن انجام کار', AccountLevel.ledger,
      AccountType.asset, '1300'),
  _SeedAccount('130101', 'سپرده نگه‌داشته‌شده', AccountLevel.detail,
      AccountType.asset, '1301'),
  _SeedAccount(
      '2000', 'بدهی‌ها', AccountLevel.group, AccountType.liability, null),
  _SeedAccount('2100', 'حساب‌های پرداختنی', AccountLevel.collective,
      AccountType.liability, '2000'),
  _SeedAccount('2101', 'بستانکاران پروژه', AccountLevel.ledger,
      AccountType.liability, '2100'),
  _SeedAccount('210101', 'تأمین‌کنندگان و پیمانکاران جزء', AccountLevel.detail,
      AccountType.liability, '2101'),
  _SeedAccount('2200', 'مالیات و عوارض', AccountLevel.collective,
      AccountType.liability, '2000'),
  _SeedAccount('2201', 'مالیات بر ارزش افزوده', AccountLevel.ledger,
      AccountType.liability, '2200'),
  _SeedAccount('220101', 'مالیات صورت‌وضعیت', AccountLevel.detail,
      AccountType.liability, '2201'),
  _SeedAccount(
      '3000', 'حقوق صاحبان سهام', AccountLevel.group, AccountType.equity, null),
  _SeedAccount(
      '3100', 'سرمایه', AccountLevel.collective, AccountType.equity, '3000'),
  _SeedAccount(
      '3101', 'سرمایه مالک', AccountLevel.ledger, AccountType.equity, '3100'),
  _SeedAccount('310101', 'سرمایه ثبت‌شده', AccountLevel.detail,
      AccountType.equity, '3101'),
  _SeedAccount('3200', 'سود و زیان انباشته', AccountLevel.collective,
      AccountType.equity, '3000'),
  _SeedAccount('3201', 'سود و زیان انباشته', AccountLevel.ledger,
      AccountType.equity, '3200'),
  _SeedAccount('320101', 'مانده انباشته', AccountLevel.detail,
      AccountType.equity, '3201'),
  _SeedAccount(
      '4000', 'درآمدها', AccountLevel.group, AccountType.revenue, null),
  _SeedAccount('4100', 'درآمد پیمان‌ها', AccountLevel.collective,
      AccountType.revenue, '4000'),
  _SeedAccount('4101', 'درآمد صورت‌وضعیت تأییدشده', AccountLevel.ledger,
      AccountType.revenue, '4100'),
  _SeedAccount('410101', 'درآمد پیمانکاری', AccountLevel.detail,
      AccountType.revenue, '4101'),
  _SeedAccount(
      '5000', 'هزینه‌ها', AccountLevel.group, AccountType.expense, null),
  _SeedAccount('5100', 'هزینه‌های پروژه', AccountLevel.collective,
      AccountType.expense, '5000'),
  _SeedAccount('5101', 'هزینه اجرایی پروژه', AccountLevel.ledger,
      AccountType.expense, '5100'),
  _SeedAccount('510101', 'هزینه‌های شناسایی‌شده', AccountLevel.detail,
      AccountType.expense, '5101'),
  _SeedAccount('1202', 'مطالبات از مشتریان', AccountLevel.ledger,
      AccountType.asset, '1200'),
  _SeedAccount('120201', 'حساب‌های دریافتنی مشتریان', AccountLevel.detail,
      AccountType.asset, '1202'),
  _SeedAccount(
      '1302', 'سپرده بیمه', AccountLevel.ledger, AccountType.asset, '1300'),
  _SeedAccount('130201', 'سپرده بیمه نزد تأمین اجتماعی', AccountLevel.detail,
      AccountType.asset, '1302'),
  _SeedAccount('1401', 'دارایی‌های ثابت', AccountLevel.ledger,
      AccountType.asset, '1000'),
  _SeedAccount(
      '140101', 'دارایی ثابت', AccountLevel.detail, AccountType.asset, '1401'),
  _SeedAccount('1402', 'استهلاک انباشته دارایی ثابت', AccountLevel.ledger,
      AccountType.asset, '1000'),
  _SeedAccount('140201', 'استهلاک انباشته', AccountLevel.detail,
      AccountType.asset, '1402'),
  _SeedAccount('2102', 'حقوق و دستمزد پرداختنی', AccountLevel.ledger,
      AccountType.liability, '2100'),
  _SeedAccount('210201', 'خالص حقوق پرداختنی', AccountLevel.detail,
      AccountType.liability, '2102'),
  _SeedAccount('2103', 'مالیات حقوق پرداختنی', AccountLevel.ledger,
      AccountType.liability, '2100'),
  _SeedAccount('210301', 'مالیات حقوق', AccountLevel.detail,
      AccountType.liability, '2103'),
  _SeedAccount('2202', 'بیمه پرداختنی', AccountLevel.ledger,
      AccountType.liability, '2200'),
  _SeedAccount('220201', 'بیمه تأمین اجتماعی پرداختنی', AccountLevel.detail,
      AccountType.liability, '2202'),
  _SeedAccount('2203', 'ارزش افزوده فروش', AccountLevel.ledger,
      AccountType.liability, '2200'),
  _SeedAccount('220301', 'مالیات ارزش افزوده فروش', AccountLevel.detail,
      AccountType.liability, '2203'),
  _SeedAccount(
      '4102', 'درآمد فروش', AccountLevel.ledger, AccountType.revenue, '4000'),
  _SeedAccount('410201', 'فروش کالا و خدمات', AccountLevel.detail,
      AccountType.revenue, '4102'),
  _SeedAccount('4103', 'سود واگذاری دارایی', AccountLevel.ledger,
      AccountType.revenue, '4000'),
  _SeedAccount('410301', 'سود فروش دارایی ثابت', AccountLevel.detail,
      AccountType.revenue, '4103'),
  _SeedAccount('5102', 'هزینه حقوق و دستمزد', AccountLevel.ledger,
      AccountType.expense, '5000'),
  _SeedAccount(
      '510201', 'هزینه حقوق', AccountLevel.detail, AccountType.expense, '5102'),
  _SeedAccount(
      '5103', 'هزینه بیمه', AccountLevel.ledger, AccountType.expense, '5000'),
  _SeedAccount('510301', 'هزینه بیمه تأمین اجتماعی', AccountLevel.detail,
      AccountType.expense, '5103'),
  _SeedAccount('5104', 'هزینه استهلاک', AccountLevel.ledger,
      AccountType.expense, '5000'),
  _SeedAccount('510401', 'هزینه استهلاک دارایی', AccountLevel.detail,
      AccountType.expense, '5104'),
  _SeedAccount('5105', 'زیان واگذاری دارایی', AccountLevel.ledger,
      AccountType.expense, '5000'),
  _SeedAccount('510501', 'زیان فروش دارایی ثابت', AccountLevel.detail,
      AccountType.expense, '5105'),
];

final accountingChart = <AccountingChartAccount>[
  for (final account in _chart)
    AccountingChartAccount(
      code: account.code,
      name: account.name,
      levelCode: account.level.code,
      typeCode: account.type.code,
      parent: account.parent,
    ),
];

class JournalEntryRecord {
  const JournalEntryRecord({
    required this.id,
    required this.entryNo,
    required this.date,
    required this.description,
    required this.sourceType,
    required this.contractTitle,
    this.contractId,
    this.sourceId,
  });
  final int id;
  final int entryNo;
  final String date;
  final String description;
  final String sourceType;
  final int? contractId;
  final int? sourceId;
  final String contractTitle;
}

class LedgerLineRecord {
  const LedgerLineRecord({
    required this.entryId,
    required this.accountId,
    required this.debitRial,
    required this.creditRial,
    required this.description,
  });
  final int entryId;
  final int accountId;
  final int debitRial;
  final int creditRial;
  final String description;
}

class AccountingSnapshot {
  const AccountingSnapshot({
    required this.accounts,
    required this.entries,
    required this.lines,
  });
  final List<AccountingAccount> accounts;
  final List<JournalEntryRecord> entries;
  final List<LedgerLineRecord> lines;

  List<({int accountId, int debitRial, int creditRial})> get reportLines => [
        for (final line in lines)
          (
            accountId: line.accountId,
            debitRial: line.debitRial,
            creditRial: line.creditRial,
          ),
      ];
  TrialBalance get trialBalance => buildTrialBalance(accounts, reportLines);
  FinancialStatements get statements =>
      buildFinancialStatements(accounts, reportLines);
}

/// The general ledger is a projection of the real financial documents plus
/// immutable manual entries. Rebuilding is deterministic and cannot invent
/// revenue: only APPROVED statements are recognised.
extension AccountingStore on OfflineStore {
  Future<AccountingSnapshot> accountingSnapshot(int companyId) async {
    await rebuildLedger(companyId);
    final accountRows = await db.query('accounting_accounts',
        where: 'company_id=?', whereArgs: [companyId], orderBy: 'code');
    final entryRows = await db.rawQuery('''
      SELECT e.*, COALESCE(c.title,'') AS contract_title
      FROM journal_entries e
      LEFT JOIN contracts c ON c.id=e.contract_id
      WHERE e.company_id=? AND e.status='POSTED'
      ORDER BY e.entry_date, e.entry_no
    ''', [companyId]);
    final lineRows = await db.rawQuery('''
      SELECT l.* FROM journal_lines l
      JOIN journal_entries e ON e.id=l.entry_id
      WHERE e.company_id=? AND e.status='POSTED'
      ORDER BY l.entry_id, l.id
    ''', [companyId]);
    return AccountingSnapshot(
      accounts: [
        for (final row in accountRows)
          AccountingAccount(
            id: row['id'] as int,
            companyId: row['company_id'] as int,
            code: row['code'].toString(),
            name: row['name'].toString(),
            level: AccountLevel.values
                .firstWhere((level) => level.code == row['level']),
            type: AccountType.values
                .firstWhere((type) => type.code == row['account_type']),
            parentId: row['parent_id'] as int?,
            active: (row['is_active'] as int) == 1,
          ),
      ],
      entries: [
        for (final row in entryRows)
          JournalEntryRecord(
            id: row['id'] as int,
            entryNo: row['entry_no'] as int,
            date: row['entry_date'].toString(),
            description: row['description'].toString(),
            sourceType: row['source_type'].toString(),
            contractId: row['contract_id'] as int?,
            sourceId: row['source_id'] as int?,
            contractTitle: row['contract_title'].toString(),
          ),
      ],
      lines: [
        for (final row in lineRows)
          LedgerLineRecord(
            entryId: row['entry_id'] as int,
            accountId: row['account_id'] as int,
            debitRial: row['debit_rial'] as int,
            creditRial: row['credit_rial'] as int,
            description: (row['description'] ?? '').toString(),
          ),
      ],
    );
  }

  Future<void> seedAccountingAccounts(int companyId) =>
      db.transaction((txn) => _seedAccountsIn(txn, companyId));

  Future<int> rebuildLedger(int companyId) async {
    return db.transaction((txn) async {
      await _seedAccountsIn(txn, companyId);
      final accounts = await txn.query('accounting_accounts',
          columns: ['id', 'code'],
          where: 'company_id=?',
          whereArgs: [companyId]);
      final byCode = {
        for (final row in accounts) row['code'].toString(): row['id'] as int
      };
      // Only the legacy deterministic projection rows are rebuilt. Manual
      // entries and atomically posted v16 operational entries stay untouched.
      final closed = await txn.query('fiscal_periods',
          columns: ['start_date', 'end_date'],
          where: "company_id=? AND status='CLOSED'",
          whereArgs: [companyId]);
      bool inClosedPeriod(String date) => closed.any((row) {
            final start = row['start_date'] as String;
            final end = row['end_date'] as String;
            return date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
          });
      // Existing entries are never deleted or rewritten: a revised document
      // keeps its original, reversal and revision entries. Rebuild only fills
      // in documents that have no journal entry yet (legacy data or repairs),
      // which is why every posting carries an idempotency key.
      final maxRow = await txn.rawQuery(
          'SELECT COALESCE(MAX(entry_no),0) AS n FROM journal_entries '
          'WHERE company_id=?',
          [companyId]);
      var nextNo = ((maxRow.first['n'] as int?) ?? 0) + 1;
      var created = 0;

      Future<void> post({
        required int? contractId,
        required String date,
        required String description,
        required String sourceType,
        required int sourceId,
        required List<({String code, int debit, int credit})> lines,
      }) async {
        if (inClosedPeriod(date)) return;
        final existing = await txn.query('journal_entries',
            columns: ['id'],
            where: 'source_type=? AND source_id=?',
            whereArgs: [sourceType, sourceId],
            limit: 1);
        if (existing.isNotEmpty) return;
        final effective =
            lines.where((line) => line.debit > 0 || line.credit > 0).toList();
        final debitTotal =
            effective.fold<int>(0, (sum, line) => sum + line.debit);
        final creditTotal =
            effective.fold<int>(0, (sum, line) => sum + line.credit);
        if (debitTotal <= 0 || debitTotal != creditTotal) {
          throw StateError('سند خودکار نامتوازن است: $description');
        }
        final entryId = await txn.insert('journal_entries', {
          'company_id': companyId,
          'contract_id': contractId,
          'entry_no': nextNo,
          'idempotency_key': 'LEGACY-$sourceType-$sourceId',
          'entry_date': date,
          'description': description,
          'source_type': sourceType,
          'source_id': sourceId,
          'status': 'DRAFT',
        });
        for (final line in effective) {
          final accountId = byCode[line.code];
          if (accountId == null) {
            throw StateError('حساب ${line.code} در کدینگ شرکت نیست.');
          }
          await txn.insert('journal_lines', {
            'entry_id': entryId,
            'account_id': accountId,
            'debit_rial': line.debit,
            'credit_rial': line.credit,
            'description': description,
          });
        }
        await txn.update('journal_entries', {'status': 'POSTED'},
            where: 'id=?', whereArgs: [entryId]);
        nextNo++;
        created++;
      }

      final expenses = await txn.rawQuery('''
        SELECT e.id, e.contract_id, e.expense_date, e.amount_rial, e.category
        FROM expenses e JOIN contracts c ON c.id=e.contract_id
        WHERE c.company_id=? ORDER BY e.id
      ''', [companyId]);
      for (final row in expenses) {
        final amount = row['amount_rial'] as int;
        if (amount <= 0) continue;
        await post(
          contractId: row['contract_id'] as int,
          date: row['expense_date'].toString(),
          description: 'شناسایی هزینه — ${row['category']}',
          sourceType: 'EXPENSE',
          sourceId: row['id'] as int,
          lines: [
            (code: '510101', debit: amount, credit: 0),
            (code: '210101', debit: 0, credit: amount),
          ],
        );
      }

      // A payment settles an expense payable only up to its allocated amount.
      // The unallocated remainder is a real advance to the supplier, not a
      // negative payable; mixing the two would misstate both accounts.
      final payments = await txn.rawQuery('''
        SELECT p.id, p.contract_id, p.payment_date, p.amount_rial,
          p.payment_method,
          COALESCE((SELECT SUM(a.amount_rial)
            FROM expense_payment_allocations a
            WHERE a.payment_id=p.id),0) AS allocated_rial
        FROM payments p JOIN contracts c ON c.id=p.contract_id
        WHERE c.company_id=? ORDER BY p.id
      ''', [companyId]);
      for (final row in payments) {
        final amount = row['amount_rial'] as int;
        if (amount <= 0) continue;
        final rawAllocated = row['allocated_rial'] as int;
        final allocated = rawAllocated > amount ? amount : rawAllocated;
        final advance = amount - allocated;
        await post(
          contractId: row['contract_id'] as int,
          date: row['payment_date'].toString(),
          description: advance == 0
              ? 'تسویه بدهی تأمین‌کننده یا پیمانکار جزء'
              : allocated == 0
                  ? 'پیش‌پرداخت مستقل به تأمین‌کننده'
                  : 'پرداخت تأمین‌کننده با بخشی پیش‌پرداخت',
          sourceType: 'PAYMENT',
          sourceId: row['id'] as int,
          lines: [
            if (allocated > 0) (code: '210101', debit: allocated, credit: 0),
            if (advance > 0) (code: '115001', debit: advance, credit: 0),
            (
              code: settlementAccount(row['payment_method']?.toString()),
              debit: 0,
              credit: amount
            ),
          ],
        );
      }

      final receipts = await txn.rawQuery('''
        SELECT r.id, r.contract_id, r.receipt_date, r.amount_rial,
          r.payment_method
        FROM receipts r JOIN contracts c ON c.id=r.contract_id
        WHERE c.company_id=? ORDER BY r.id
      ''', [companyId]);
      for (final row in receipts) {
        final amount = row['amount_rial'] as int;
        if (amount <= 0) continue;
        await post(
          contractId: row['contract_id'] as int,
          date: row['receipt_date'].toString(),
          description: 'دریافت وجه از کارفرما',
          sourceType: 'RECEIPT',
          sourceId: row['id'] as int,
          lines: [
            (
              code: settlementAccount(row['payment_method']?.toString()),
              debit: amount,
              credit: 0
            ),
            (code: '120101', debit: 0, credit: amount),
          ],
        );
      }

      final statements = await txn.rawQuery('''
        SELECT s.id, s.contract_id, s.statement_date, s.statement_no,
          s.gross_rial, s.vat_rial, s.deductions_rial
        FROM statements s JOIN contracts c ON c.id=s.contract_id
        WHERE c.company_id=? AND s.status='APPROVED' ORDER BY s.id
      ''', [companyId]);
      for (final row in statements) {
        final gross = row['gross_rial'] as int;
        final vat = (row['vat_rial'] as int?) ?? 0;
        final deductions = (row['deductions_rial'] as int?) ?? 0;
        final net = gross + vat - deductions;
        if (gross + vat <= 0) continue;
        await post(
          contractId: row['contract_id'] as int,
          date: row['statement_date'].toString(),
          description:
              'شناسایی درآمد صورت‌وضعیت ${row['statement_no']} (تأییدشده)',
          sourceType: 'STATEMENT',
          sourceId: row['id'] as int,
          lines: [
            (code: '120101', debit: net, credit: 0),
            (code: '130101', debit: deductions, credit: 0),
            (code: '410101', debit: 0, credit: gross),
            (code: '220101', debit: 0, credit: vat),
          ],
        );
      }
      return created;
    });
  }

  /// Post any operational document that has no journal entry yet. Safe to
  /// run repeatedly because every posting carries an idempotency key.
  Future<int> rebuildOperationalPostings(int companyId) async {
    return db
        .transaction((txn) => GlPoster.rebuildMissingPostings(txn, companyId));
  }

  /// Compare operational financial documents with the general ledger.
  Future<GlReconciliationReport> reconcileLedger(int companyId) async {
    return db.transaction((txn) async {
      final items = await GlPoster.expectedPostings(txn, companyId);
      final missing = [
        for (final item in items)
          if (!item.posted) item
      ];
      final ledger = await txn.rawQuery('''
        SELECT e.*, COALESCE((SELECT SUM(debit_rial) FROM journal_lines
          WHERE entry_id=e.id),0) AS debit_total,
          COALESCE((SELECT SUM(credit_rial) FROM journal_lines
          WHERE entry_id=e.id),0) AS credit_total,
          EXISTS (SELECT 1 FROM journal_entries r
            WHERE r.reversal_of=e.id) AS is_reversed
        FROM journal_entries e
        WHERE e.company_id=? AND e.status='POSTED'
        ORDER BY e.entry_no
      ''', [companyId]);
      var debitTotal = 0;
      var creditTotal = 0;
      for (final row in ledger) {
        debitTotal += (row['debit_total'] as int?) ?? 0;
        creditTotal += (row['credit_total'] as int?) ?? 0;
      }
      final operationalTypes = {
        'EXPENSE',
        'PAYMENT',
        'RECEIPT',
        'STATEMENT',
        'INSURANCE_CERTIFICATE',
        'PAYROLL',
        'RETENTION_RELEASE',
        'FINAL_STATEMENT',
        'SALES_INVOICE',
        'SALES_RETURN',
        'CUSTOMER_RECEIPT',
        'ASSET_ACQUISITION',
        'ASSET_DEPRECIATION',
        'ASSET_DISPOSAL'
      };
      final orphanEntries = <GlPostingRecord>[
        for (final row in ledger)
          if (operationalTypes.contains(row['source_type']) &&
              row['source_type'] != 'REVERSAL' &&
              row['reversal_of'] == null &&
              (row['is_reversed'] as int) == 0 &&
              !items.any((item) => item.postedEntryId == (row['id'] as int)))
            GlPostingRecord(
              id: row['id'] as int,
              entryNo: row['entry_no'] as int,
              entryDate: row['entry_date'].toString(),
              description: row['description'].toString(),
              sourceType: row['source_type'].toString(),
              sourceId: row['source_id'] as int?,
              idempotencyKey: row['idempotency_key'] as String?,
              reversalOf: row['reversal_of'] as int?,
              debitRial: row['debit_total'] as int,
              creditRial: row['credit_total'] as int,
            ),
      ];
      return GlReconciliationReport(
        totalOperationalRecords: items.length,
        postedRecords: items.where((item) => item.posted).length,
        missing: missing,
        orphanEntries: orphanEntries,
        debitTotalRial: debitTotal,
        creditTotalRial: creditTotal,
        balanced: debitTotal == creditTotal,
      );
    });
  }

  /// Trace one operational document to its journal entry.
  Future<Map<String, Object?>?> journalEntryForSource(
      int companyId, String sourceType, int sourceId) async {
    final rows = await db.query('journal_entries',
        where: 'company_id=? AND source_type=? AND source_id=?',
        whereArgs: [companyId, sourceType, sourceId],
        limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// All journal lines attached to one entry, with account codes.
  Future<List<Map<String, Object?>>> journalLinesOf(int entryId) async {
    return db.rawQuery('''
      SELECT l.*, a.code AS account_code, a.name AS account_name
      FROM journal_lines l JOIN accounting_accounts a ON a.id=l.account_id
      WHERE l.entry_id=? ORDER BY l.id
    ''', [entryId]);
  }

  Future<int> addManualJournal({
    required int companyId,
    int? contractId,
    required String date,
    required String description,
    required List<JournalLineInput> lines,
  }) async {
    final problem = validateManualJournal(
        date: date, description: description, lines: lines);
    if (problem != null) throw ArgumentError(problem);
    return db.transaction((txn) => _insertManualJournal(txn,
        companyId: companyId,
        contractId: contractId,
        date: date,
        description: description,
        lines: lines));
  }

  Future<int> _insertManualJournal(
    DatabaseExecutor txn, {
    required int companyId,
    int? contractId,
    required String date,
    required String description,
    required List<JournalLineInput> lines,
  }) async {
    final problem = validateManualJournal(
        date: date, description: description, lines: lines);
    if (problem != null) throw ArgumentError(problem);
    await _seedAccountsIn(txn, companyId);
    final ids = lines.map((line) => line.accountId).toSet().toList();
    final placeholders = List.filled(ids.length, '?').join(',');
    final rows = await txn.query('accounting_accounts',
        columns: ['id'],
        where: 'company_id=? AND is_active=1 AND id IN ($placeholders)',
        whereArgs: [companyId, ...ids]);
    if (rows.length != ids.length) {
      throw ArgumentError('یک یا چند حساب انتخاب‌شده معتبر یا فعال نیست.');
    }
    final maxRow = await txn.rawQuery(
        'SELECT COALESCE(MAX(entry_no),0) AS n FROM journal_entries '
        'WHERE company_id=?',
        [companyId]);
    final number = ((maxRow.first['n'] as int?) ?? 0) + 1;
    final entryId = await txn.insert('journal_entries', {
      'company_id': companyId,
      'contract_id': contractId,
      'entry_no': number,
      'entry_date': date.trim(),
      'description': description.trim(),
      'source_type': 'MANUAL',
      'source_id': null,
      'status': 'DRAFT',
    });
    for (final line in lines) {
      await txn.insert('journal_lines', {
        'entry_id': entryId,
        'account_id': line.accountId,
        'debit_rial': line.debitRial,
        'credit_rial': line.creditRial,
        'description': line.description.trim().isEmpty
            ? description.trim()
            : line.description.trim(),
      });
    }
    await txn.update('journal_entries', {'status': 'POSTED'},
        where: 'id=?', whereArgs: [entryId]);
    return entryId;
  }

  Future<int> reverseManualJournal({
    required int companyId,
    required int entryId,
    String? description,
  }) {
    return db.transaction((txn) async {
      final entries = await txn.query('journal_entries',
          where: 'id=? AND company_id=? AND source_type=? AND status=?',
          whereArgs: [entryId, companyId, 'MANUAL', 'POSTED'],
          limit: 1);
      if (entries.isEmpty) {
        throw StateError('فقط سند دستی ثبت‌شده قابل اصلاح معکوس است.');
      }
      final lines = await txn.query('journal_lines',
          where: 'entry_id=?', whereArgs: [entryId], orderBy: 'id');
      if (lines.isEmpty) throw StateError('ردیف‌های سند پیدا نشد.');
      final reversed = [
        for (final row in lines)
          JournalLineInput(
            accountId: row['account_id'] as int,
            debitRial: row['credit_rial'] as int,
            creditRial: row['debit_rial'] as int,
            description: 'اصلاح معکوس سند ${entries.single['entry_no']}',
          ),
      ];
      return _insertManualJournal(
        txn,
        companyId: companyId,
        contractId: entries.single['contract_id'] as int?,
        date: DateTime.now().toIso8601String().substring(0, 10),
        description: (description ?? '').trim().isEmpty
            ? 'اصلاح معکوس سند شماره ${entries.single['entry_no']}'
            : description!.trim(),
        lines: reversed,
      );
    });
  }

  Future<void> _seedAccountsIn(DatabaseExecutor txn, int companyId) async {
    final existing = await txn.query('accounting_accounts',
        columns: ['id', 'code'], where: 'company_id=?', whereArgs: [companyId]);
    final ids = {
      for (final row in existing) row['code'].toString(): row['id'] as int
    };
    for (final account in _chart) {
      if (ids.containsKey(account.code)) continue;
      final parentId = account.parent == null ? null : ids[account.parent!];
      final id = await txn.insert('accounting_accounts', {
        'company_id': companyId,
        'code': account.code,
        'name': account.name,
        'level': account.level.code,
        'parent_id': parentId,
        'account_type': account.type.code,
        'is_active': 1,
      });
      ids[account.code] = id;
    }
  }
}

String settlementAccount(String? method) => switch (method) {
      'CASH' => '110101',
      'CHECK' => '110301',
      _ => '110201',
    };
