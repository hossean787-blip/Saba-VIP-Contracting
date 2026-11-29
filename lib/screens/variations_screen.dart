import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/offline_store.dart';
import '../data/variation_store.dart';
import '../finance/variation_model.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

/// Variation orders with an approval lifecycle. Only approved rows affect the
/// displayed contractual impact; approving locks the row.
class VariationsScreen extends StatefulWidget {
  const VariationsScreen({
    super.key,
    required this.store,
    required this.companyId,
    required this.contractId,
  });
  final OfflineStore store;
  final int companyId;
  final int contractId;

  @override
  State<VariationsScreen> createState() => _VariationsScreenState();
}

class _VariationsScreenState extends State<VariationsScreen> {
  late Future<VariationSummary> future;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store
      .variations(companyId: widget.companyId, contractId: widget.contractId);

  Future<void> _refresh() async {
    setState(_load);
    await future;
  }

  Future<void> _add() async {
    if (busy) return;
    final number = TextEditingController();
    final title = TextEditingController();
    final description = TextEditingController();
    final basis = TextEditingController();
    final amount = TextEditingController();
    final days = TextEditingController(text: '0');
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
              const Text('ثبت دستورکار / تغییر قرارداد',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              const Text(
                'اثر مبلغی و زمانی را از سند ابلاغ استخراج کنید. '
                'تنها تغییرات تأییدشده در جمع اثر قرارداد محاسبه می‌شوند.',
                style: TextStyle(fontSize: 11, color: muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: number,
                maxLength: 60,
                decoration: const InputDecoration(
                    labelText: 'شماره دستورکار *', hintText: 'مثلاً CO-014'),
              ),
              TextField(
                controller: title,
                maxLength: 160,
                decoration: const InputDecoration(
                    labelText: 'عنوان تغییر *',
                    hintText: 'مثلاً تغییر خط لوله و خاکبرداری اضافه'),
              ),
              JalaliDateField(
                label: 'تاریخ ابلاغ',
                value: date,
                onChanged: (value) => updateSheet(() => date = value ?? date),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: basis,
                maxLength: 160,
                decoration: const InputDecoration(
                    labelText: 'مرجع مستند *',
                    hintText: 'شماره نامه، صورت‌جلسه یا بند قرارداد'),
              ),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                      value: true,
                      label: Text('افزایش کار/مبلغ'),
                      icon: Icon(Icons.add)),
                  ButtonSegment(
                      value: false,
                      label: Text('کاهش کار/مبلغ'),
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
                    labelText: rial ? 'اثر مبلغی (ریال)' : 'اثر مبلغی (تومان)'),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: rial,
                title: const Text('ثبت مبلغ به ریال'),
                onChanged: submitting
                    ? null
                    : (value) => updateSheet(() => rial = value),
              ),
              TextField(
                controller: days,
                keyboardType:
                    const TextInputType.numberWithOptions(signed: true),
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                decoration: const InputDecoration(
                    labelText: 'اثر زمانی (روز)',
                    helperText: 'منفی یعنی کاهش مدت؛ صفر یعنی بدون اثر زمانی'),
              ),
              TextField(
                controller: description,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'شرح اختیاری تغییر',
                    hintText: 'دامنه کار، محل یا آثار اجرایی'),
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
                          final magnitude = raw.isEmpty
                              ? 0
                              : (rial
                                  ? int.tryParse(raw)
                                  : tomanToRial(raw, allowZero: true));
                          final dayText = normalizeDigits(days.text)
                              .replaceAll(RegExp(r'[,٬،\s]'), '')
                              .trim();
                          final dayValue =
                              dayText.isEmpty ? 0 : int.tryParse(dayText);
                          if (magnitude == null || dayValue == null) {
                            updateSheet(() => error =
                                'اثر مبلغی یا اثر زمانی را به‌درستی وارد کنید.');
                            return;
                          }
                          final signed = positive ? magnitude : -magnitude;
                          try {
                            validateVariationDraft(
                              number: number.text,
                              date: date,
                              title: title.text,
                              description: description.text,
                              amountRial: signed,
                              timeImpactDays: dayValue,
                              basisRef: basis.text,
                            );
                          } catch (problem) {
                            updateSheet(() => error = problem.toString());
                            return;
                          }
                          updateSheet(() {
                            submitting = true;
                            error = null;
                          });
                          try {
                            await widget.store.addVariation(
                              companyId: widget.companyId,
                              contractId: widget.contractId,
                              number: number.text,
                              date: date,
                              title: title.text,
                              description: description.text,
                              amountRial: signed,
                              timeImpactDays: dayValue,
                              basisRef: basis.text,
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
                  label: const Text('ثبت پیش‌نویس دستورکار'),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'پس از تأیید، ردیف تغییرناپذیر می‌شود و اصلاح آن '
                'فقط با دستورکار جدید و مستند انجام می‌شود.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 11),
              ),
            ]),
          ),
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      number.dispose();
      title.dispose();
      description.dispose();
      basis.dispose();
      amount.dispose();
      days.dispose();
    });
    if (saved == true && mounted) {
      setState(() => busy = true);
      try {
        await _refresh();
        if (mounted) showFeedback(context, 'دستورکار به‌صورت پیش‌نویس ثبت شد.');
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
  }

  Future<void> _decide(VariationEntry entry, String status) async {
    if (busy) return;
    final approve = status == 'APPROVED';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'تأیید دستورکار' : 'رد دستورکار'),
        content: Text('دستورکار ${entry.number} با اثر مبلغی '
            '${tomanLabel(entry.amountRial)} و اثر زمانی '
            '${entry.timeImpactDays} روز ${approve ? 'تأیید' : 'رد'} می‌شود. '
            '${approve ? 'پس از تأیید قابل ویرایش یا حذف نیست.' : ''}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(approve ? 'تأیید نهایی' : 'ثبت رد')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.store.decideVariation(
          companyId: widget.companyId,
          contractId: widget.contractId,
          variationId: entry.id,
          status: status);
      await _refresh();
      if (mounted) showFeedback(context, 'تصمیم دستورکار ثبت شد.');
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ثبت تصمیم انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete(VariationEntry entry) async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('حذف پیش‌نویس'),
        content: Text('دستورکار ${entry.number} حذف می‌شود. '
            'این عملیات برای ردیف تأییدشده مجاز نیست.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.store.deleteVariation(
          companyId: widget.companyId,
          contractId: widget.contractId,
          variationId: entry.id);
      await _refresh();
      if (mounted) showFeedback(context, 'دستورکار حذف شد.');
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'حذف انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _metric(String caption, String value, Color tint) => VipCard(
        padding: const EdgeInsets.all(13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(caption, style: const TextStyle(fontSize: 12, color: muted)),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(value,
                style: TextStyle(
                    color: tint, fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  Color _statusColor(String status) => switch (status) {
        'APPROVED' => mint,
        'REJECTED' => const Color(0xFFFFB1A4),
        _ => champagne,
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('دستورکارها و تغییرات'),
          actions: [
            IconButton(
                tooltip: 'ثبت دستورکار',
                onPressed: busy ? null : _add,
                icon: const Icon(Icons.add)),
          ],
        ),
        body: FutureBuilder<VariationSummary>(
          future: future,
          builder: (context, state) {
            if (state.hasError) {
              return Center(
                  child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('بارگذاری تغییرات ممکن نشد: ${state.error}'),
              ));
            }
            if (!state.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final data = state.data!;
            return RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
                children: [
                  const Text('کنترل تغییرات پیمان',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                    'اثر دستورکارها جدا از مبلغ اولیه و تعدیل قیمت نگه '
                    'داشته می‌شود. فقط ردیف تأییدشده در جمع اثر می‌آید.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 15),
                  Row(children: [
                    Expanded(
                        child: _metric('اثر مبلغی تأییدشده',
                            tomanLabel(data.approvedAmountRial), champagne)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _metric('اثر زمانی تأییدشده',
                            '${data.approvedTimeDays} روز', mint)),
                  ]),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                        child: _metric(
                            'تأییدشده', '${data.approvedCount} مورد', mint)),
                    const SizedBox(width: 10),
                    Expanded(
                        child: _metric(
                            'در انتظار تصمیم',
                            '${data.draftCount} مورد',
                            const Color(0xFFFFC0A4))),
                  ]),
                  const SizedBox(height: 22),
                  SectionHeading('ریز دستورکارها',
                      trailing: TextButton.icon(
                          onPressed: busy ? null : _add,
                          icon: const Icon(Icons.add, size: 17),
                          label: const Text('ثبت'))),
                  const SizedBox(height: 8),
                  if (data.isEmpty)
                    const EmptyView(
                      title: 'دستورکاری ثبت نشده',
                      subtitle:
                          'برای هر تغییر مستند، شماره، مرجع و اثر مبلغی/زمانی را ثبت کنید.',
                      icon: Icons.assignment_outlined,
                    ),
                  for (final entry in data.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: VipCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(
                                        '${entry.number} · ${entry.title}',
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15))),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                      color: _statusColor(entry.status)
                                          .withValues(alpha: .14),
                                      borderRadius: BorderRadius.circular(9)),
                                  child: Text(entry.statusLabel,
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: _statusColor(entry.status))),
                                ),
                              ]),
                              const SizedBox(height: 7),
                              Text(
                                  'اثر مبلغی: ' +
                                      (entry.amountRial > 0 ? '+' : '') +
                                      tomanLabel(entry.amountRial),
                                  style: const TextStyle(
                                      color: champagne,
                                      fontWeight: FontWeight.w700)),
                              Text('اثر زمانی: ${entry.timeImpactDays} روز'),
                              const SizedBox(height: 4),
                              Text('تاریخ ابلاغ: ${jalaliLabel(entry.date)}',
                                  style: const TextStyle(
                                      fontSize: 11, color: muted)),
                              Text('مرجع: ${entry.basisRef}',
                                  style: const TextStyle(
                                      fontSize: 11, color: muted)),
                              if (entry.description.isNotEmpty)
                                Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(entry.description,
                                        style: const TextStyle(
                                            fontSize: 11, color: muted))),
                              if (entry.status == 'DRAFT')
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Row(children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _decide(entry, 'APPROVED'),
                                        icon: const Icon(
                                            Icons.verified_outlined,
                                            size: 17),
                                        label: const Text('تأیید'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: busy
                                            ? null
                                            : () => _decide(entry, 'REJECTED'),
                                        icon: const Icon(Icons.block, size: 17),
                                        label: const Text('رد'),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    IconButton(
                                      onPressed:
                                          busy ? null : () => _delete(entry),
                                      tooltip: 'حذف پیش‌نویس',
                                      icon: const Icon(Icons.delete_outline,
                                          color: muted),
                                    ),
                                  ]),
                                ),
                              if (entry.status == 'REJECTED')
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed:
                                        busy ? null : () => _delete(entry),
                                    icon: const Icon(Icons.delete_outline,
                                        size: 17),
                                    label: const Text('حذف ردیف ردشده'),
                                  ),
                                ),
                            ]),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'تأیید در این برنامه یک رکورد داخلی است و جای '
                    'تأیید کارفرما/مشاور یا دستورکار رسمی را نمی‌گیرد. '
                    'تغییرات تأییدشده در گزارش PDF و Excel نیز نمایش داده می‌شوند.',
                    style: TextStyle(color: muted, fontSize: 12, height: 1.6),
                  ),
                ],
              ),
            );
          },
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: busy ? null : _add,
          icon: const Icon(Icons.add),
          label: const Text('دستورکار جدید'),
        ),
      );
}
