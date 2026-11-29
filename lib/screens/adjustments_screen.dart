import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/contract_adjustment_store.dart';
import '../data/offline_store.dart';
import '../finance/adjustment_model.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

/// Documented contract adjustments. The contract row itself is never rewritten;
/// the adjusted value is derived from the immutable adjustment lines.
class ContractAdjustmentsScreen extends StatefulWidget {
  const ContractAdjustmentsScreen({
    super.key,
    required this.store,
    required this.companyId,
    required this.contractId,
  });
  final OfflineStore store;
  final int companyId;
  final int contractId;

  @override
  State<ContractAdjustmentsScreen> createState() =>
      _ContractAdjustmentsScreenState();
}

class _ContractAdjustmentsScreenState extends State<ContractAdjustmentsScreen> {
  late Future<ContractAdjustmentLedger> future;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store.contractAdjustmentLedger(
      companyId: widget.companyId, contractId: widget.contractId);

  Future<void> _refresh() async {
    setState(_load);
    await future;
  }

  Future<void> _add() async {
    if (saving) return;
    final title = TextEditingController();
    final basis = TextEditingController();
    final amount = TextEditingController();
    var positive = true;
    var rial = false;
    var date = isoDay(DateTime.now());
    var submitting = false;
    String? error;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => StatefulBuilder(
        builder: (sheetContext, updateSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              18, 22, 18, MediaQuery.viewInsetsOf(sheetContext).bottom + 24),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('ثبت تعدیل مستند قرارداد',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              const Text(
                'مبلغ تعدیل را از سند ابلاغ یا مصوبه استخراج کنید. '
                'هیچ شاخص یا ضریب رسمی به‌صورت خودکار اعمال نمی‌شود.',
                style: TextStyle(fontSize: 11, color: muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: title,
                maxLength: 160,
                decoration: const InputDecoration(
                    labelText: 'عنوان تعدیل *',
                    hintText: 'مثلاً تعدیل ناشی از ابلاغ قیمت جدید'),
              ),
              JalaliDateField(
                label: 'تاریخ سند تعدیل',
                value: date,
                onChanged: (value) => updateSheet(() => date = value ?? date),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: basis,
                maxLength: 160,
                decoration: const InputDecoration(
                    labelText: 'مرجع مستند *',
                    hintText: 'شماره نامه، بند قرارداد یا شماره صورت‌جلسه'),
              ),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                      value: true,
                      label: Text('افزایش مبلغ'),
                      icon: Icon(Icons.add)),
                  ButtonSegment(
                      value: false,
                      label: Text('کاهش مبلغ'),
                      icon: Icon(Icons.remove)),
                ],
                selected: {positive},
                onSelectionChanged: submitting
                    ? null
                    : (values) => updateSheet(() => positive = values.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                decoration: InputDecoration(
                  labelText: rial ? 'مبلغ تعدیل (ریال)' : 'مبلغ تعدیل (تومان)',
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: rial,
                title: const Text('ثبت مبلغ به ریال'),
                onChanged: submitting
                    ? null
                    : (value) => updateSheet(() => rial = value),
              ),
              if (error != null) ...[
                Text(error!,
                    style: const TextStyle(
                        color: Color(0xFFFFB1A4), fontSize: 12)),
                const SizedBox(height: 8),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          final raw = normalizeDigits(amount.text)
                              .replaceAll(RegExp(r'[,٬،\s]'), '');
                          final magnitude = rial
                              ? int.tryParse(raw)
                              : tomanToRial(amount.text, allowZero: false);
                          if (magnitude == null || magnitude <= 0) {
                            updateSheet(() =>
                                error = 'مبلغ تعدیل را به‌درستی وارد کنید.');
                            return;
                          }
                          final signed = positive ? magnitude : -magnitude;
                          try {
                            validateAdjustmentEntry(
                                title: title.text,
                                date: date,
                                basisRef: basis.text,
                                amountRial: signed);
                          } catch (problem) {
                            updateSheet(() => error = problem.toString());
                            return;
                          }
                          updateSheet(() {
                            submitting = true;
                            error = null;
                          });
                          try {
                            await widget.store.addContractAdjustment(
                              companyId: widget.companyId,
                              contractId: widget.contractId,
                              title: title.text,
                              date: date,
                              basisRef: basis.text,
                              amountRial: signed,
                            );
                            if (sheetContext.mounted) {
                              Navigator.pop(sheetContext, true);
                            }
                          } catch (problem) {
                            if (sheetContext.mounted) {
                              updateSheet(() {
                                submitting = false;
                                error = 'ثبت انجام نشد: $problem';
                              });
                            }
                          }
                        },
                  icon: const Icon(Icons.post_add_outlined),
                  label: const Text('ثبت تعدیل'),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'ردیف تعدیل پس از ثبت قابل ویرایش یا حذف نیست؛ '
                'اصلاح با ردیف مستند معکوس انجام می‌شود.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 11),
              ),
            ]),
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      title.dispose();
      basis.dispose();
      amount.dispose();
    });
    if (saved == true && mounted) {
      setState(() => saving = true);
      try {
        await _refresh();
        if (mounted) showFeedback(context, 'تعدیل مستند ثبت شد.');
      } finally {
        if (mounted) setState(() => saving = false);
      }
    }
  }

  Widget _metric(String caption, int value, Color tint) => VipCard(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(caption, style: const TextStyle(fontSize: 12, color: muted)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(tomanLabel(value),
                style: TextStyle(
                    color: tint, fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('تعدیل مستند قرارداد'),
          actions: [
            IconButton(
                tooltip: 'ثبت تعدیل جدید',
                onPressed: saving ? null : _add,
                icon: const Icon(Icons.add)),
          ],
        ),
        body: FutureBuilder<ContractAdjustmentLedger>(
          future: future,
          builder: (context, state) {
            if (state.hasError) {
              return Center(
                  child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('بارگذاری تعدیل‌ها ممکن نشد: ${state.error}'),
              ));
            }
            if (!state.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final ledger = state.data!;
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
                children: [
                  const Text('ارزش تعدیل‌شده پیمان',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                    'مبلغ اولیه قرارداد تغییر نمی‌کند؛ ارزش جاری از جمع '
                    'مبلغ اولیه و ردیف‌های تعدیل مستند محاسبه می‌شود.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 15),
                  Row(children: [
                    Expanded(
                        child: _metric('مبلغ اولیه قرارداد',
                            ledger.originalAmountRial, ivory)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _metric(
                            'جمع تعدیل‌ها', ledger.totalRial, champagne)),
                  ]),
                  const SizedBox(height: 10),
                  _metric('ارزش جاری قرارداد', ledger.adjustedAmountRial, mint),
                  const SizedBox(height: 22),
                  SectionHeading('ردیف‌های تعدیل',
                      trailing: TextButton.icon(
                          onPressed: saving ? null : _add,
                          icon: const Icon(Icons.add, size: 17),
                          label: const Text('ثبت'))),
                  const SizedBox(height: 8),
                  if (!ledger.hasAdjustments)
                    const EmptyView(
                      title: 'تعدیلی ثبت نشده',
                      subtitle:
                          'اگر ابلاغیه، مصوبه یا سند تعدیل دارید، آن را با مرجع دقیق ثبت کنید.',
                      icon: Icons.tune_outlined,
                    ),
                  for (final line in ledger.lines)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: VipCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(line.title,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15))),
                                Text(
                                    line.amountRial > 0
                                        ? '+ ' + tomanLabel(line.amountRial)
                                        : '− ' +
                                            tomanLabel(line.amountRial.abs()),
                                    style: TextStyle(
                                        color: line.amountRial > 0
                                            ? mint
                                            : const Color(0xFFFFB1A4),
                                        fontWeight: FontWeight.w800)),
                              ]),
                              const SizedBox(height: 6),
                              Text('تاریخ سند: ${jalaliLabel(line.date)}',
                                  style: const TextStyle(
                                      fontSize: 11, color: muted)),
                              const SizedBox(height: 4),
                              Text('مرجع مستند: ${line.basisRef}',
                                  style: const TextStyle(
                                      fontSize: 11, color: muted)),
                            ]),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'تعدیل، درآمد نقدی یا دریافت جدید ایجاد نمی‌کند و '
                    'به‌تنهایی مبنای صدور صورت‌وضعیت نیست. '
                    'تأیید کارفرما، مشاور و مبانی قانونی باید جداگانه مستند شود.',
                    style: TextStyle(color: muted, fontSize: 12, height: 1.6),
                  ),
                ],
              ),
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: saving ? null : _add,
          icon: const Icon(Icons.add),
          label: const Text('تعدیل جدید'),
        ),
      );
}
