/// Pure double-entry accounting rules. No database or Flutter dependency.
enum AccountType {
  asset('ASSET', 'دارایی'),
  liability('LIABILITY', 'بدهی'),
  equity('EQUITY', 'حقوق صاحبان سهام'),
  revenue('REVENUE', 'درآمد'),
  expense('EXPENSE', 'هزینه');

  const AccountType(this.code, this.label);
  final String code;
  final String label;
}

enum AccountLevel {
  group('GROUP', 'گروه'),
  collective('COLLECTIVE', 'کل'),
  ledger('LEDGER', 'معین'),
  detail('DETAIL', 'تفصیلی');

  const AccountLevel(this.code, this.label);
  final String code;
  final String label;
}

class AccountingAccount {
  const AccountingAccount({
    required this.id,
    required this.companyId,
    required this.code,
    required this.name,
    required this.level,
    required this.type,
    this.parentId,
    this.active = true,
  });
  final int id;
  final int companyId;
  final String code;
  final String name;
  final AccountLevel level;
  final AccountType type;
  final int? parentId;
  final bool active;

  String get fullLabel => '$code — $name';
}

class JournalLineInput {
  const JournalLineInput({
    required this.accountId,
    required this.debitRial,
    required this.creditRial,
    this.description = '',
  });
  final int accountId;
  final int debitRial;
  final int creditRial;
  final String description;
}

/// A manual entry is valid only when every line hits exactly one side and the
/// whole entry balances to the rial. Zero-rial lines are never accepted.
String? validateManualJournal({
  required String date,
  required String description,
  required List<JournalLineInput> lines,
}) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
    return 'تاریخ سند معتبر نیست.';
  }
  if (description.trim().length < 3 || description.trim().length > 300) {
    return 'شرح سند باید بین ۳ تا ۳۰۰ نویسه باشد.';
  }
  if (lines.length < 2) return 'سند حسابداری باید حداقل دو ردیف داشته باشد.';
  var debit = 0;
  var credit = 0;
  for (final line in lines) {
    if (line.debitRial < 0 || line.creditRial < 0) {
      return 'مبلغ بدهکار یا بستانکار نمی‌تواند منفی باشد.';
    }
    final oneSide = (line.debitRial > 0) != (line.creditRial > 0);
    if (!oneSide) {
      return 'هر ردیف باید دقیقاً در یک طرف بدهکار یا بستانکار باشد.';
    }
    debit += line.debitRial;
    credit += line.creditRial;
  }
  if (debit <= 0) return 'مبلغ سند باید بزرگ‌تر از صفر باشد.';
  if (debit != credit) {
    final difference = (debit - credit).abs();
    return 'سند متوازن نیست؛ اختلاف ${difference.toString()} ریال است.';
  }
  return null;
}

class TrialBalanceRow {
  const TrialBalanceRow({
    required this.account,
    required this.debitRial,
    required this.creditRial,
  });
  final AccountingAccount account;
  final int debitRial;
  final int creditRial;
  int get balanceRial => debitRial - creditRial;
}

class TrialBalance {
  const TrialBalance(this.rows);
  final List<TrialBalanceRow> rows;
  int get totalDebitRial => rows.fold(0, (sum, row) => sum + row.debitRial);
  int get totalCreditRial => rows.fold(0, (sum, row) => sum + row.creditRial);
  bool get balanced => totalDebitRial == totalCreditRial;
}

class FinancialStatements {
  const FinancialStatements({
    required this.revenueRial,
    required this.expenseRial,
    required this.assetRial,
    required this.liabilityRial,
    required this.equityRial,
    required this.debitRial,
    required this.creditRial,
  });
  final int revenueRial;
  final int expenseRial;
  final int assetRial;
  final int liabilityRial;
  final int equityRial;
  final int debitRial;
  final int creditRial;

  int get netProfitRial => revenueRial - expenseRial;
  int get equityWithProfitRial => equityRial + netProfitRial;
  bool get balanced =>
      debitRial == creditRial &&
      assetRial == liabilityRial + equityWithProfitRial;
}

/// Builds the trial balance from posted lines only. Accounts without movement
/// are omitted so the report mirrors the ledger instead of the chart.
TrialBalance buildTrialBalance(List<AccountingAccount> accounts,
    List<({int accountId, int debitRial, int creditRial})> lines) {
  final byId = {for (final account in accounts) account.id: account};
  final debit = <int, int>{};
  final credit = <int, int>{};
  for (final line in lines) {
    if (!byId.containsKey(line.accountId)) continue;
    debit[line.accountId] = (debit[line.accountId] ?? 0) + line.debitRial;
    credit[line.accountId] = (credit[line.accountId] ?? 0) + line.creditRial;
  }
  final ids = {...debit.keys, ...credit.keys}.toList()
    ..sort((a, b) => byId[a]!.code.compareTo(byId[b]!.code));
  return TrialBalance([
    for (final id in ids)
      TrialBalanceRow(
        account: byId[id]!,
        debitRial: debit[id] ?? 0,
        creditRial: credit[id] ?? 0,
      ),
  ]);
}

FinancialStatements buildFinancialStatements(List<AccountingAccount> accounts,
    List<({int accountId, int debitRial, int creditRial})> lines) {
  final byId = {for (final account in accounts) account.id: account};
  var revenue = 0;
  var expense = 0;
  var assets = 0;
  var liabilities = 0;
  var equity = 0;
  var debit = 0;
  var credit = 0;
  for (final line in lines) {
    final account = byId[line.accountId];
    if (account == null) continue;
    debit += line.debitRial;
    credit += line.creditRial;
    final net = line.debitRial - line.creditRial;
    switch (account.type) {
      case AccountType.asset:
        assets += net;
      case AccountType.liability:
        liabilities += -net;
      case AccountType.equity:
        equity += -net;
      case AccountType.revenue:
        revenue += -net;
      case AccountType.expense:
        expense += net;
    }
  }
  return FinancialStatements(
    revenueRial: revenue,
    expenseRial: expense,
    assetRial: assets,
    liabilityRial: liabilities,
    equityRial: equity,
    debitRial: debit,
    creditRial: credit,
  );
}
