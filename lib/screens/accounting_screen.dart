import 'package:flutter/material.dart';
import '../accounting/accounting_model.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/accounting_store.dart';
import '../data/offline_store.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

class AccountingScreen extends StatefulWidget {
  const AccountingScreen(
      {super.key, required this.store, required this.company});
  final OfflineStore store;
  final Map<String, Object?> company;

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen> {
  late Future<AccountingSnapshot> future;
  int get companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store.accountingSnapshot(companyId);

  Future<void> _refresh() async {
    setState(_load);
    await future;
  }

  String _source(String code) => switch (code) {
        'MANUAL' => 'سند دستی',
        'EXPENSE' => 'هزینه شناسایی‌شده',
        'PAYMENT' => 'پرداخت',
        'RECEIPT' => 'دریافت',
        'STATEMENT' => 'صورت‌وضعیت تأییدشده',
        _ => code,
      };

  Future<void> _openManual() async {
    final snapshot = await widget.store.accountingSnapshot(companyId);
    final contracts = await widget.store.contracts(companyId);
    if (!mounted) return;
    final accounts = snapshot.accounts.where((a) => a.active).toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    final saved = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ManualJournalSheet(
        store: widget.store,
        companyId: companyId,
        accounts: accounts,
        contracts: contracts,
      ),
    );
    if (saved == true && mounted) {
      await _refresh();
      if (mounted) showFeedback(context, 'سند دستی متوازن ثبت شد.');
    }
  }

  Future<void> _reverse(
      AccountingSnapshot snapshot, JournalEntryRecord e) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ثبت سند اصلاحی معکوس'),
        content: Text('سند شماره ${e.entryNo} با یک سند معکوس جدید اصلاح '
            'می‌شود؛ سند اصلی برای ردیابی حذف نمی‌شود.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ثبت معکوس')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.store
          .reverseManualJournal(companyId: companyId, entryId: e.id);
      await _refresh();
      if (mounted) showFeedback(context, 'سند اصلاحی معکوس ثبت شد.');
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ثبت سند اصلاحی انجام نشد: $error', error: true);
      }
    }
  }

  Widget _summary(AccountingSnapshot snapshot) {
    final trial = snapshot.trialBalance;
    return VipCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(trial.balanced ? Icons.verified_rounded : Icons.warning_rounded,
              color: trial.balanced ? mint : const Color(0xFFFFA9A1)),
          const SizedBox(width: 9),
          Expanded(
              child: Text(
                  trial.balanced
                      ? 'دفتر کل متوازن است'
                      : 'دفتر کل نامتوازن است؛ ثبت را بررسی کنید',
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          Text('${snapshot.entries.length} سند',
              style: const TextStyle(color: muted, fontSize: 12)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _amount('جمع بدهکار', trial.totalDebitRial)),
          const SizedBox(width: 10),
          Expanded(child: _amount('جمع بستانکار', trial.totalCreditRial)),
        ]),
        const SizedBox(height: 9),
        const Text(
            'دفتر از اسناد واقعی برنامه بازسازی می‌شود؛ فقط صورت‌وضعیت تأییدشده درآمد شناسایی می‌کند.',
            style: TextStyle(color: muted, fontSize: 11, height: 1.5)),
      ]),
    );
  }

  Widget _amount(String label, int rial) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(tomanLabel(rial),
                style: const TextStyle(
                    color: champagne, fontWeight: FontWeight.w800)),
          ),
        ],
      );

  Widget _journal(AccountingSnapshot snapshot) {
    final accounts = {for (final a in snapshot.accounts) a.id: a};
    final linesByEntry = <int, List<LedgerLineRecord>>{};
    for (final line in snapshot.lines) {
      linesByEntry.putIfAbsent(line.entryId, () => []).add(line);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        _summary(snapshot),
        const SizedBox(height: 18),
        const SectionHeading('دفتر روزنامه'),
        const SizedBox(height: 10),
        if (snapshot.entries.isEmpty)
          const EmptyView(
              title: 'سندی در دفتر نیست',
              subtitle:
                  'با ثبت هزینه، پرداخت، دریافت یا صورت‌وضعیت تأییدشده، دفتر خودکار ساخته می‌شود.',
              icon: Icons.menu_book_outlined),
        for (final entry in snapshot.entries.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VipCard(
              padding: EdgeInsets.zero,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                tilePadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                title: Row(children: [
                  Text('#${entry.entryNo}',
                      style: const TextStyle(
                          color: champagne, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(entry.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Text(
                      '${_source(entry.sourceType)} • ${jalaliLabel(entry.date)}'
                      '${entry.contractTitle.isEmpty ? '' : ' • ${entry.contractTitle}'}',
                      style: const TextStyle(fontSize: 11, color: muted)),
                ),
                children: [
                  for (final line in linesByEntry[entry.id] ?? const [])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(
                          flex: 5,
                          child: Text(
                              accounts[line.accountId]?.fullLabel ?? 'حساب',
                              style: const TextStyle(fontSize: 11)),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                              line.debitRial == 0
                                  ? '—'
                                  : tomanLabel(line.debitRial),
                              textAlign: TextAlign.left,
                              style:
                                  const TextStyle(fontSize: 11, color: mint)),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                              line.creditRial == 0
                                  ? '—'
                                  : tomanLabel(line.creditRial),
                              textAlign: TextAlign.left,
                              style: const TextStyle(
                                  fontSize: 11, color: champagne)),
                        ),
                      ]),
                    ),
                  if (entry.sourceType == 'MANUAL')
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => _reverse(snapshot, entry),
                        icon: const Icon(Icons.undo_rounded, size: 17),
                        label: const Text('ثبت سند اصلاحی معکوس'),
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _trial(AccountingSnapshot snapshot) {
    final trial = snapshot.trialBalance;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        _amount('جمع بدهکار', trial.totalDebitRial),
        const SizedBox(height: 6),
        _amount('جمع بستانکار', trial.totalCreditRial),
        const SizedBox(height: 14),
        const SectionHeading('تراز آزمایشی'),
        const SizedBox(height: 10),
        if (trial.rows.isEmpty)
          const EmptyView(
              title: 'گردشی برای تراز نیست',
              subtitle: 'ابتدا اسناد مالی را ثبت کنید.',
              icon: Icons.balance_outlined)
        else
          VipCard(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              const Row(children: [
                Expanded(flex: 3, child: Text('حساب', style: _headStyle)),
                Expanded(
                    flex: 2,
                    child: Text('بدهکار',
                        textAlign: TextAlign.left, style: _headStyle)),
                Expanded(
                    flex: 2,
                    child: Text('بستانکار',
                        textAlign: TextAlign.left, style: _headStyle)),
              ]),
              const Divider(color: Color(0x225F6B7A)),
              for (final row in trial.rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(children: [
                    Expanded(
                      flex: 3,
                      child: Text('${row.account.code}\n${row.account.name}',
                          style: const TextStyle(fontSize: 11, height: 1.35)),
                    ),
                    Expanded(
                        flex: 2,
                        child: Text(
                            row.debitRial == 0
                                ? '—'
                                : tomanLabel(row.debitRial),
                            textAlign: TextAlign.left,
                            style: const TextStyle(fontSize: 11))),
                    Expanded(
                        flex: 2,
                        child: Text(
                            row.creditRial == 0
                                ? '—'
                                : tomanLabel(row.creditRial),
                            textAlign: TextAlign.left,
                            style: const TextStyle(fontSize: 11))),
                  ]),
                ),
              const Divider(color: Color(0x225F6B7A)),
              Row(children: [
                const Expanded(
                    flex: 3, child: Text('جمع کل', style: _headStyle)),
                Expanded(
                    flex: 2,
                    child: Text(tomanLabel(trial.totalDebitRial),
                        textAlign: TextAlign.left,
                        style: const TextStyle(
                            fontSize: 11,
                            color: mint,
                            fontWeight: FontWeight.w700))),
                Expanded(
                    flex: 2,
                    child: Text(tomanLabel(trial.totalCreditRial),
                        textAlign: TextAlign.left,
                        style: const TextStyle(
                            fontSize: 11,
                            color: champagne,
                            fontWeight: FontWeight.w700))),
              ]),
            ]),
          ),
      ],
    );
  }

  Widget _statements(AccountingSnapshot snapshot) {
    final sheet = snapshot.statements;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        const SectionHeading('صورت سود و زیان'),
        const SizedBox(height: 9),
        VipCard(
          child: Column(children: [
            _statementRow('درآمد صورت‌وضعیت‌های تأییدشده', sheet.revenueRial),
            _statementRow('هزینه‌های شناسایی‌شده', sheet.expenseRial),
            const Divider(color: Color(0x225F6B7A)),
            _statementRow(sheet.netProfitRial >= 0 ? 'سود دوره' : 'زیان دوره',
                sheet.netProfitRial,
                color:
                    sheet.netProfitRial >= 0 ? mint : const Color(0xFFFFA9A1)),
          ]),
        ),
        const SizedBox(height: 8),
        const Text(
            'درآمد فقط از صورت‌وضعیت تأییدشده و هزینه از اسناد هزینه شناسایی می‌شود؛ دریافت نقدی درآمد جدید نیست.',
            style: TextStyle(color: muted, fontSize: 11, height: 1.5)),
        const SizedBox(height: 22),
        const SectionHeading('ترازنامه'),
        const SizedBox(height: 9),
        VipCard(
          child: Column(children: [
            _statementRow('دارایی‌ها', sheet.assetRial),
            _statementRow('بدهی‌ها', sheet.liabilityRial),
            _statementRow('حقوق صاحبان سهام', sheet.equityRial),
            _statementRow('سود (زیان) دوره', sheet.netProfitRial),
            const Divider(color: Color(0x225F6B7A)),
            _statementRow('جمع بدهی و حقوق صاحبان سهام',
                sheet.liabilityRial + sheet.equityWithProfitRial),
            const SizedBox(height: 5),
            Row(children: [
              Icon(
                  sheet.balanced ? Icons.verified_rounded : Icons.warning_amber,
                  color: sheet.balanced ? mint : const Color(0xFFFFA9A1),
                  size: 19),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(
                      sheet.balanced
                          ? 'معادله حسابداری متوازن است.'
                          : 'معادله حسابداری متوازن نیست؛ اسناد بررسی شوند.',
                      style: const TextStyle(fontSize: 11, color: muted))),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        const Text(
            'سود دوره، سود قطعی مالیاتی نیست و هزینه‌های تخصیص‌نیافته یا قوانین مالیاتی در آن لحاظ نشده است.',
            style: TextStyle(color: muted, fontSize: 11, height: 1.5)),
      ],
    );
  }

  Widget _statementRow(String label, int rial, {Color color = ivory}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(fontSize: 12, color: muted))),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(tomanLabel(rial),
                style: TextStyle(
                    fontSize: 12, color: color, fontWeight: FontWeight.w700)),
          ),
        ]),
      );

  Widget _accounts(AccountingSnapshot snapshot) {
    final trial = snapshot.trialBalance;
    final movement = {for (final row in trial.rows) row.account.id: row};
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
      children: [
        const Text(
            'کدینگ چهارسطحی: گروه، کل، معین و تفصیلی. حساب‌های زیر دارای گردش هستند.',
            style: TextStyle(color: muted, fontSize: 12, height: 1.6)),
        const SizedBox(height: 14),
        for (final type in AccountType.values) ...[
          SectionHeading(type.label),
          const SizedBox(height: 7),
          for (final account in snapshot.accounts.where((a) => a.type == type))
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: VipCard(
                padding: const EdgeInsets.all(11),
                child: Row(children: [
                  Text(account.code,
                      style: const TextStyle(
                          color: champagne,
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(account.name,
                          style: const TextStyle(fontSize: 12))),
                  Text(account.level.label,
                      style: const TextStyle(fontSize: 10, color: muted)),
                  const SizedBox(width: 10),
                  if (movement.containsKey(account.id))
                    Text(tomanLabel(movement[account.id]!.balanceRial.abs()),
                        style: const TextStyle(fontSize: 11, color: ivory)),
                ]),
              ),
            ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('حسابداری و دفتر کل'),
            actions: [
              IconButton(
                  tooltip: 'بازسازی دفتر از اسناد',
                  onPressed: _refresh,
                  icon: const Icon(Icons.sync_rounded)),
            ],
            bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              tabs: [
                Tab(text: 'روزنامه'),
                Tab(text: 'تراز آزمایشی'),
                Tab(text: 'سود و زیان'),
                Tab(text: 'کدینگ حساب‌ها'),
              ],
            ),
          ),
          body: FutureBuilder<AccountingSnapshot>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('خطا در ساخت دفتر کل: ${snapshot.error}'),
                ));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              return TabBarView(children: [
                _journal(data),
                _trial(data),
                _statements(data),
                _accounts(data),
              ]);
            },
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _openManual,
            icon: const Icon(Icons.post_add_rounded),
            label: const Text('سند دستی'),
          ),
        ),
      );
}

const _headStyle =
    TextStyle(fontSize: 10, color: muted, fontWeight: FontWeight.w700);

class _ManualJournalSheet extends StatefulWidget {
  const _ManualJournalSheet({
    required this.store,
    required this.companyId,
    required this.accounts,
    required this.contracts,
  });
  final OfflineStore store;
  final int companyId;
  final List<AccountingAccount> accounts;
  final List<Map<String, Object?>> contracts;

  @override
  State<_ManualJournalSheet> createState() => _ManualJournalSheetState();
}

class _ManualJournalSheetState extends State<_ManualJournalSheet> {
  final formKey = GlobalKey<FormState>();
  final description = TextEditingController();
  final amount = TextEditingController();
  late String date;
  int? debitId;
  int? creditId;
  int? contractId;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
    if (widget.accounts.isNotEmpty) {
      debitId = _preferred('510101') ?? widget.accounts.first.id;
      creditId = _preferred('110201') ??
          (widget.accounts.length > 1
              ? widget.accounts[1].id
              : widget.accounts.first.id);
    }
  }

  int? _preferred(String code) {
    for (final account in widget.accounts) {
      if (account.code == code) return account.id;
    }
    return null;
  }

  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (saving || !formKey.currentState!.validate()) return;
    if (debitId == null || creditId == null) {
      showFeedback(context, 'حساب بدهکار و بستانکار را انتخاب کنید.',
          error: true);
      return;
    }
    if (debitId == creditId) {
      showFeedback(context, 'حساب بدهکار و بستانکار نمی‌توانند یکی باشند.',
          error: true);
      return;
    }
    final rial = tomanToRial(amount.text, allowZero: false);
    if (rial == null) {
      showFeedback(context, 'مبلغ سند را درست وارد کنید.', error: true);
      return;
    }
    setState(() => saving = true);
    try {
      await widget.store.addManualJournal(
        companyId: widget.companyId,
        contractId: contractId,
        date: date,
        description: description.text,
        lines: [
          JournalLineInput(accountId: debitId!, debitRial: rial, creditRial: 0),
          JournalLineInput(
              accountId: creditId!, debitRial: 0, creditRial: rial),
        ],
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ثبت سند انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('سند حسابداری دستی',
                      style:
                          TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                      'سند به‌صورت دوطرفه و متوازن ثبت می‌شود و پس از ثبت قابل حذف نیست؛ اصلاح فقط با سند معکوس انجام می‌شود.',
                      style:
                          TextStyle(color: muted, fontSize: 11, height: 1.5)),
                  const SizedBox(height: 14),
                  JalaliDateField(
                      label: 'تاریخ سند',
                      value: date,
                      onChanged: (value) {
                        if (value != null) setState(() => date = value);
                      }),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: description,
                    maxLength: 300,
                    decoration: const InputDecoration(labelText: 'شرح سند *'),
                    validator: (value) => (value ?? '').trim().length < 3
                        ? 'شرح حداقل ۳ نویسه باشد'
                        : null,
                  ),
                  DropdownButtonFormField<int>(
                    initialValue: contractId,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'پروژه (اختیاری)'),
                    items: [
                      const DropdownMenuItem<int>(
                          value: null, child: Text('بدون پروژه / عمومی')),
                      for (final contract in widget.contracts)
                        DropdownMenuItem<int>(
                          value: contract['id'] as int,
                          child: Text(
                              '${contract['contract_no']} — ${contract['title']}',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() => contractId = value),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: debitId,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'حساب بدهکار *'),
                    items: [
                      for (final account in widget.accounts)
                        DropdownMenuItem<int>(
                          value: account.id,
                          child: Text(account.fullLabel,
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() => debitId = value),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: creditId,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'حساب بستانکار *'),
                    items: [
                      for (final account in widget.accounts)
                        DropdownMenuItem<int>(
                          value: account.id,
                          child: Text(account.fullLabel,
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: saving
                        ? null
                        : (value) => setState(() => creditId = value),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: amount,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'مبلغ (تومان) *'),
                    validator: (value) =>
                        tomanToRial(value ?? '', allowZero: false) == null
                            ? 'مبلغ مثبت وارد کنید'
                            : null,
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: saving ? null : _save,
                    icon: const Icon(Icons.check_rounded),
                    label: Text(saving ? 'در حال ثبت...' : 'ثبت سند متوازن'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
