import 'package:flutter/material.dart';
import '../budget/budget_model.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/budget_store.dart';
import '../data/offline_store.dart';
import '../finance/expense_catalog.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

class BudgetTab extends StatefulWidget {
  const BudgetTab({
    super.key,
    required this.store,
    required this.company,
    required this.contracts,
  });

  final OfflineStore store;
  final Map<String, Object?> company;
  final List<Map<String, Object?>> contracts;

  @override
  State<BudgetTab> createState() => _BudgetTabState();
}

class _BudgetTabState extends State<BudgetTab> {
  int? contractId;
  late Future<List<Map<String, Object?>>> future;

  int get companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    contractId = widget.contracts.isEmpty
        ? null
        : widget.contracts.first['id'] as int;
    _load();
  }

  @override
  void didUpdateWidget(covariant BudgetTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contracts != widget.contracts &&
        !widget.contracts.any((row) => row['id'] == contractId)) {
      contractId = widget.contracts.isEmpty
          ? null
          : widget.contracts.first['id'] as int;
      _load();
    }
  }

  void _load() {
    final id = contractId;
    future = id == null
        ? Future.value(<Map<String, Object?>>[])
        : widget.store.contractBudgets(companyId, id);
  }

  Future<void> _newBudget() async {
    final id = contractId;
    if (id == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _BudgetSheet(
        store: widget.store,
        companyId: companyId,
        contractId: id,
      ),
    );
    if (saved == true && mounted) setState(_load);
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    try {
      await action();
      if (mounted) {
        setState(_load);
        showFeedback(context, success);
      }
    } catch (error) {
      if (mounted) showFeedback(context, 'عملیات انجام نشد: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.contracts.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(18),
        child: EmptyView(
          title: 'قراردادی ثبت نشده',
          subtitle: 'برای تعریف بودجه ابتدا یک قرارداد ایجاد کنید.',
          icon: Icons.account_balance_wallet_outlined,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        children: [
          DropdownButtonFormField<int>(
            key: ValueKey('budget-contract-$contractId'),
            initialValue: contractId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'قرارداد موردنظر',
              prefixIcon: Icon(Icons.folder_outlined),
            ),
            items: [
              for (final row in widget.contracts)
                DropdownMenuItem<int>(
                  value: row['id'] as int,
                  child: Text(row['title'].toString(),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) {
              setState(() {
                contractId = value;
                _load();
              });
            },
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _newBudget,
              icon: const Icon(Icons.add_chart_rounded),
              label: const Text('تعریف بودجه جدید'),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Text('خواندن بودجه‌ها انجام نشد: ${snapshot.error}',
                        textAlign: TextAlign.center),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final rows = snapshot.data!;
                if (rows.isEmpty) {
                  return const Center(
                    child: EmptyView(
                      title: 'هنوز بودجه‌ای تعریف نشده',
                      subtitle:
                          'برای کنترل هزینه، بودجه کل پروژه یا بودجه هر سرفصل را ثبت کنید.',
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                  );
                }
                final approved = rows.where((row) =>
                    row['status'] == 'APPROVED' || row['status'] == 'CLOSED');
                final overruns = approved.where((row) =>
                    (row['actual_rial'] as int) > (row['budget_rial'] as int)).length;
                return RefreshIndicator(
                  onRefresh: () async {
                    setState(_load);
                    await future;
                  },
                  child: ListView(
                    children: [
                      VipCard(
                        child: Row(
                          children: [
                            Expanded(
                              child: _SummaryMetric(
                                label: 'بودجه‌های مصوب',
                                value: approved.length.toString(),
                                icon: Icons.verified_outlined,
                                color: mint,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _SummaryMetric(
                                label: 'دارای اضافه‌هزینه',
                                value: overruns.toString(),
                                icon: Icons.warning_amber_rounded,
                                color: overruns > 0
                                    ? const Color(0xFFFFA69B)
                                    : champagne,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (final row in rows) _BudgetCard(
                        row: row,
                        onApprove: () => _run(
                          () => widget.store.approveContractBudget(
                              companyId, row['id'] as int),
                          'بودجه تصویب شد.',
                        ),
                        onClose: () => _run(
                          () => widget.store.closeContractBudget(
                              companyId, row['id'] as int),
                          'بودجه بسته شد.',
                        ),
                        onCancel: () => _run(
                          () => widget.store.cancelContractBudget(
                              companyId, row['id'] as int),
                          'پیش‌نویس بودجه لغو شد.',
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label, value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 4),
          Text(value,
              style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w800)),
        ],
      );
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.row,
    required this.onApprove,
    required this.onClose,
    required this.onCancel,
  });
  final Map<String, Object?> row;
  final VoidCallback onApprove, onClose, onCancel;

  @override
  Widget build(BuildContext context) {
    final budget = row['budget_rial'] as int;
    final actual = row['actual_rial'] as int;
    final paid = row['paid_rial'] as int;
    final variance = budgetVarianceRial(budgetRial: budget, actualRial: actual);
    final ratio = budgetUsageRatio(budgetRial: budget, actualRial: actual);
    final status = row['status'].toString();
    final categoryCode = row['category_code'].toString();
    final category = categoryCode == budgetCategoryAll
        ? 'تمام سرفصل‌ها'
        : expenseCategoryByCode(categoryCode)?.name ?? categoryCode;
    final progressColor = ratio > 1
        ? const Color(0xFFFF8F83)
        : ratio >= .8
            ? champagne
            : mint;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: VipCard(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(row['title'].toString(),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                _BudgetStatus(status: status),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '$category • ${jalaliLabel(row['period_start']?.toString())} تا ${jalaliLabel(row['period_end']?.toString())}',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _MoneyLine(label: 'بودجه', value: budget)),
                Expanded(child: _MoneyLine(label: 'هزینه واقعی', value: actual)),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.0, 1.0).toDouble(),
                minHeight: 8,
                backgroundColor: panelLight,
                valueColor: AlwaysStoppedAnimation<Color>(progressColor),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: Text(
                    variance >= 0
                        ? 'مانده بودجه: ${tomanLabel(variance)}'
                        : 'اضافه‌هزینه: ${tomanLabel(-variance)}',
                    style: TextStyle(
                      color: variance < 0 ? const Color(0xFFFFA69B) : mint,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text('پرداخت‌شده: ${tomanLabel(paid)}',
                    style: const TextStyle(color: muted, fontSize: 10)),
              ],
            ),
            if (status == 'DRAFT' || status == 'APPROVED') ...[
              const Divider(height: 18),
              Wrap(
                spacing: 6,
                children: [
                  if (status == 'DRAFT')
                    TextButton.icon(
                      onPressed: onApprove,
                      icon: const Icon(Icons.check_circle_outline, size: 17),
                      label: const Text('تصویب بودجه'),
                    ),
                  if (status == 'DRAFT')
                    TextButton(
                      onPressed: onCancel,
                      child: const Text('لغو پیش‌نویس'),
                    ),
                  if (status == 'APPROVED')
                    TextButton.icon(
                      onPressed: onClose,
                      icon: const Icon(Icons.lock_outline, size: 17),
                      label: const Text('بستن بودجه'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MoneyLine extends StatelessWidget {
  const _MoneyLine({required this.label, required this.value});
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: muted, fontSize: 10)),
          const SizedBox(height: 3),
          Text(tomanLabel(value),
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
        ],
      );
}

class _BudgetStatus extends StatelessWidget {
  const _BudgetStatus({required this.status});
  final String status;

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      'APPROVED' => mint,
      'CLOSED' => const Color(0xFF9AC5FF),
      'CANCELLED' => muted,
      _ => champagne,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: .35)),
      ),
      child: Text(budgetStatusLabel(status),
          style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700)),
    );
  }
}

class _BudgetSheet extends StatefulWidget {
  const _BudgetSheet({
    required this.store,
    required this.companyId,
    required this.contractId,
  });
  final OfflineStore store;
  final int companyId, contractId;

  @override
  State<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<_BudgetSheet> {
  final title = TextEditingController();
  final amount = TextEditingController();
  final note = TextEditingController();
  String categoryCode = budgetCategoryAll;
  late String periodStart;
  late String periodEnd;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    periodStart = isoDay(DateTime(now.year, now.month, 1));
    periodEnd = isoDay(DateTime(now.year, now.month + 1, 0));
  }

  @override
  void dispose() {
    title.dispose();
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      final rial = int.tryParse(
        normalizeDigits(amount.text).replaceAll(RegExp(r'[,٬،\\s]'), ''),
      );
      if (rial == null || rial <= 0) {
        throw ArgumentError('مبلغ بودجه را به ریال و به‌صورت عدد صحیح وارد کنید.');
      }
      await widget.store.addContractBudget(
        widget.companyId,
        widget.contractId,
        title: title.text,
        categoryCode: categoryCode,
        budgetRial: rial,
        periodStart: periodStart,
        periodEnd: periodEnd,
        note: note.text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) showFeedback(context, 'ثبت بودجه انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(
          left: 18,
          right: 18,
          top: 20,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('تعریف بودجه پروژه',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              TextField(
                controller: title,
                textDirection: TextDirection.rtl,
                decoration: const InputDecoration(labelText: 'عنوان بودجه *'),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: categoryCode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'سرفصل هزینه'),
                items: [
                  const DropdownMenuItem(
                    value: budgetCategoryAll,
                    child: Text('تمام سرفصل‌ها'),
                  ),
                  for (final item in expenseCategories)
                    DropdownMenuItem(
                      value: item.code,
                      child: Text(item.name),
                    ),
                ],
                onChanged: (value) => setState(
                    () => categoryCode = value ?? budgetCategoryAll),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'مبلغ بودجه به ریال *',
                  helperText: 'مبلغ را به ریال وارد کنید؛ نمایش گزارش به تومان است.',
                ),
              ),
              const SizedBox(height: 10),
              JalaliDateField(
                label: 'شروع دوره',
                value: periodStart,
                onChanged: (value) {
                  if (value != null) setState(() => periodStart = value);
                },
              ),
              const SizedBox(height: 8),
              JalaliDateField(
                label: 'پایان دوره',
                value: periodEnd,
                onChanged: (value) {
                  if (value != null) setState(() => periodEnd = value);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'توضیحات (اختیاری)'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: saving ? null : _save,
                child: Text(saving ? 'در حال ثبت...' : 'ثبت پیش‌نویس بودجه'),
              ),
            ],
          ),
        ),
      );
}
