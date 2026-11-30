import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/accounting/accounting_model.dart';

AccountingAccount account(int id, String code, String name, AccountType type) =>
    AccountingAccount(
      id: id,
      companyId: 1,
      code: code,
      name: name,
      level: AccountLevel.detail,
      type: type,
    );

void main() {
  test('balanced manual journal is accepted', () {
    final problem = validateManualJournal(
      date: '2026-11-30',
      description: 'ثبت سرمایه اولیه',
      lines: const [
        JournalLineInput(accountId: 1, debitRial: 100000, creditRial: 0),
        JournalLineInput(accountId: 2, debitRial: 0, creditRial: 100000),
      ],
    );
    expect(problem, isNull);
  });

  test('unbalanced, zero and double-sided lines are rejected', () {
    expect(
        validateManualJournal(
          date: '2026-11-30',
          description: 'سند نامتوازن',
          lines: const [
            JournalLineInput(accountId: 1, debitRial: 100, creditRial: 0),
            JournalLineInput(accountId: 2, debitRial: 0, creditRial: 90),
          ],
        ),
        contains('متوازن نیست'));
    expect(
        validateManualJournal(
          date: '2026-11-30',
          description: 'ردیف دوطرفه',
          lines: const [
            JournalLineInput(accountId: 1, debitRial: 100, creditRial: 100),
            JournalLineInput(accountId: 2, debitRial: 0, creditRial: 0),
          ],
        ),
        isNotNull);
    expect(
        validateManualJournal(
          date: '2026/11/30',
          description: 'تاریخ غلط',
          lines: const [
            JournalLineInput(accountId: 1, debitRial: 100, creditRial: 0),
            JournalLineInput(accountId: 2, debitRial: 0, creditRial: 100),
          ],
        ),
        contains('تاریخ'));
  });

  test('trial balance totals both sides to the rial', () {
    final accounts = [
      account(1, '110101', 'صندوق', AccountType.asset),
      account(2, '410101', 'درآمد', AccountType.revenue),
      account(3, '510101', 'هزینه', AccountType.expense),
      account(4, '210101', 'بستانکاران', AccountType.liability),
    ];
    final trial = buildTrialBalance(accounts, [
      (accountId: 1, debitRial: 1000, creditRial: 0),
      (accountId: 2, debitRial: 0, creditRial: 1000),
      (accountId: 3, debitRial: 400, creditRial: 0),
      (accountId: 4, debitRial: 0, creditRial: 400),
    ]);
    expect(trial.totalDebitRial, 1400);
    expect(trial.totalCreditRial, 1400);
    expect(trial.balanced, isTrue);
    expect(trial.rows.map((row) => row.account.code),
        ['110101', '210101', '410101', '510101']);
  });

  test('financial statements stay balanced and exclude unknown accounts', () {
    final accounts = [
      account(1, '110101', 'صندوق', AccountType.asset),
      account(2, '410101', 'درآمد', AccountType.revenue),
      account(3, '510101', 'هزینه', AccountType.expense),
      account(4, '210101', 'بستانکاران', AccountType.liability),
    ];
    final sheet = buildFinancialStatements(accounts, [
      (accountId: 1, debitRial: 1000, creditRial: 0),
      (accountId: 2, debitRial: 0, creditRial: 1000),
      (accountId: 3, debitRial: 400, creditRial: 0),
      (accountId: 4, debitRial: 0, creditRial: 400),
      (accountId: 999, debitRial: 50, creditRial: 50),
    ]);
    expect(sheet.revenueRial, 1000);
    expect(sheet.expenseRial, 400);
    expect(sheet.netProfitRial, 600);
    expect(sheet.assetRial, 1000);
    expect(sheet.liabilityRial, 400);
    expect(sheet.equityWithProfitRial, 600);
    expect(sheet.balanced, isTrue);
  });

  test('an unbalanced ledger is reported instead of hidden', () {
    final accounts = [account(1, '110101', 'صندوق', AccountType.asset)];
    final sheet = buildFinancialStatements(
        accounts, [(accountId: 1, debitRial: 100, creditRial: 0)]);
    expect(sheet.balanced, isFalse);
  });
}
