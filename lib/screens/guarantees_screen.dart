import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/guarantee_store.dart';
import '../data/offline_store.dart';
import '../finance/guarantee_model.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

/// Contract guarantees with expiry monitoring and a release/claim lifecycle.
/// Guarantees are contingent obligations, not cash receipts or expenses.
class GuaranteesScreen extends StatefulWidget {
  const GuaranteesScreen({
    super.key,
    required this.store,
    required this.companyId,
    required this.contractId,
  });
  final OfflineStore store;
  final int companyId;
  final int contractId;

  @override
  State<GuaranteesScreen> createState() => _GuaranteesScreenState();
}

class _GuaranteesScreenState extends State<GuaranteesScreen> {
  late Future<GuaranteeSummary> future;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store
      .guarantees(companyId: widget.companyId, contractId: widget.contractId);

  Future<void> _refresh() async {
    setState(_load);
    await future;
  }

  Future<void> _add() async {
    if (busy) return;
    final number = TextEditingController();
    final issuer = TextEditingController();
    final basis = TextEditingController();
    final amount = TextEditingController();
    var typeCode = guaranteeTypes.first.code;
    var rial = false;
    var issueDate = isoDay(DateTime.now());
    var expiryDate = isoDay(DateTime.now().add(const Duration(days: 365)));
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
              const Text('ثبت ضمانت‌نامه قرارداد',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 7),
              const Text(
                'ضمانت‌نامه تعهدی احتمالی است و به‌عنوان دریافت نقدی '
                'یا هزینه ثبت نمی‌شود. شرایط مالی پس از ثبت تغییرناپذیر است.',
                style: TextStyle(fontSize: 11, color: muted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                value: typeCode,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'نوع ضمانت *'),
                items: [
                  for (final type in guaranteeTypes)
                    DropdownMenuItem(
                        value: type.code,
                        child:
                            Text(type.label, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: submitting
                    ? null
                    : (value) =>
                        updateSheet(() => typeCode = value ?? typeCode),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: number,
                maxLength: 80,
                decoration: const InputDecoration(
                    labelText: 'شماره ضمانت‌نامه *',
                    hintText: 'شماره بانکی یا بیمه‌ای'),
              ),
              TextField(
                controller: issuer,
                maxLength: 120,
                decoration: const InputDecoration(
                    labelText: 'صادرکننده (بانک/بیمه) *',
                    hintText: 'نام شعبه یا شرکت'),
              ),
              TextField(
                controller: basis,
                maxLength: 160,
                decoration: const InputDecoration(
                    labelText: 'مرجع مستند *',
                    hintText: 'بند قرارداد، نامه درخواست یا شماره صورت‌جلسه'),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: amount,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.right,
                decoration: InputDecoration(
                    labelText:
                        rial ? 'مبلغ ضمانت (ریال)' : 'مبلغ ضمانت (تومان)'),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: rial,
                title: const Text('ثبت مبلغ به ریال'),
                onChanged: submitting
                    ? null
                    : (value) => updateSheet(() => rial = value),
              ),
              JalaliDateField(
                label: 'تاریخ صدور',
                value: issueDate,
                onChanged: (value) =>
                    updateSheet(() => issueDate = value ?? issueDate),
              ),
              const SizedBox(height: 8),
              JalaliDateField(
                label: 'تاریخ سررسید',
                value: expiryDate,
                onChanged: (value) =>
                    updateSheet(() => expiryDate = value ?? expiryDate),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!,
                    style: const TextStyle(
                        color: Color(0xFFFFB1A4), fontSize: 12)),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          final raw = normalizeDigits(amount.text)
                              .replaceAll(RegExp(r'[,٬،\s]'), '');
                          final money = rial
                              ? int.tryParse(raw)
                              : tomanToRial(amount.text, allowZero: false);
                          if (money == null || money <= 0) {
                            updateSheet(
                                () => error = 'مبلغ ضمانت‌نامه را وارد کنید.');
                            return;
                          }
                          try {
                            validateGuaranteeEntry(
                              typeCode: typeCode,
                              number: number.text,
                              issuer: issuer.text,
                              amountRial: money,
                              issueDate: issueDate,
                              expiryDate: expiryDate,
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
                            await widget.store.addGuarantee(
                              companyId: widget.companyId,
                              contractId: widget.contractId,
                              typeCode: typeCode,
                              number: number.text,
                              issuer: issuer.text,
                              amountRial: money,
                              issueDate: issueDate,
                              expiryDate: expiryDate,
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
                  icon: const Icon(Icons.verified_user_outlined),
                  label: const Text('ثبت ضمانت‌نامه'),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'تمدید یا اصلاح شرایط، با ثبت ضمانت‌نامه جدید و '
                'آزادسازی مستند ردیف قبلی انجام می‌شود.',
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
      issuer.dispose();
      basis.dispose();
      amount.dispose();
    });
    if (saved == true && mounted) {
      setState(() => busy = true);
      try {
        await _refresh();
        if (mounted) showFeedback(context, 'ضمانت‌نامه ثبت شد.');
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }
  }

  Future<void> _decide(GuaranteeEntry entry, String status) async {
    if (busy) return;
    final release = status == 'RELEASED';
    final note = TextEditingController();
    final confirmed = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(release ? 'ثبت آزادسازی ضمانت‌نامه' : 'ثبت ضبط ضمانت‌نامه'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('ضمانت‌نامه ${entry.number} به مبلغ '
              '${tomanLabel(entry.amountRial)} '
              '${release ? 'آزاد' : 'ضبط'} می‌شود. این وضعیت نهایی است.'),
          const SizedBox(height: 12),
          TextField(
            controller: note,
            maxLength: 300,
            maxLines: 2,
            decoration: const InputDecoration(
                labelText: 'دلیل و مرجع مستند *',
                hintText: 'شماره نامه آزادسازی یا حکم ضبط'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, note.text.trim()),
              child: Text(release ? 'ثبت آزادسازی' : 'ثبت ضبط')),
        ],
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => note.dispose());
    if (confirmed == null || confirmed.isEmpty || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.store.decideGuarantee(
          companyId: widget.companyId,
          contractId: widget.contractId,
          guaranteeId: entry.id,
          status: status,
          note: confirmed);
      await _refresh();
      if (mounted) showFeedback(context, 'وضعیت ضمانت‌نامه ثبت شد.');
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ثبت وضعیت انجام نشد: $error', error: true);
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
        'ACTIVE' => mint,
        'CLAIMED' => const Color(0xFFFFB1A4),
        _ => muted,
      };

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: const Text('ضمانت‌نامه‌ها و سررسید'),
        actions: [
          IconButton(
              tooltip: 'ثبت ضمانت‌نامه',
              onPressed: busy ? null : _add,
              icon: const Icon(Icons.add)),
        ],
      ),
      body: FutureBuilder<GuaranteeSummary>(
        future: future,
        builder: (context, state) {
          if (state.hasError) {
            return Center(
                child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text('بارگذاری ضمانت‌نامه‌ها ممکن نشد: ${state.error}'),
            ));
          }
          if (!state.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = state.data!;
          final expiring = data.expiringCount(now);
          final expired = data.expiredCount(now);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
              children: [
                const Text('تضمین‌های قرارداد',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text(
                  'مبالغ ضمانت‌نامه به ارزش قرارداد، دریافت یا هزینه اضافه '
                  'نمی‌شوند؛ فقط تعهد احتمالی و سررسید را نشان می‌دهند.',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 15),
                Row(children: [
                  Expanded(
                      child: _metric('ضمانت فعال',
                          tomanLabel(data.activeAmountRial), champagne)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _metric(
                          'تعداد فعال', '${data.activeCount} فقره', mint)),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: _metric('سررسید تا ۳۰ روز', '$expiring فقره',
                          const Color(0xFFFFC0A4))),
                  const SizedBox(width: 10),
                  Expanded(
                      child: _metric('گذشته از سررسید', '$expired فقره',
                          const Color(0xFFFFB1A4))),
                ]),
                if (expired > 0 || expiring > 0) ...[
                  const SizedBox(height: 12),
                  VipCard(
                    child: Text(
                      'ضمانت‌نامه‌های فعال نزدیک یا گذشته از سررسید را '
                      'با سند تمدید/آزادسازی پیگیری کنید. این هشدار '
                      'سررسید حقوقی یا تعهد تمدید خودکار ایجاد نمی‌کند.',
                      style: const TextStyle(
                          color: Color(0xFFFFC0A4), fontSize: 12, height: 1.6),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                SectionHeading('ریز ضمانت‌نامه‌ها',
                    trailing: TextButton.icon(
                        onPressed: busy ? null : _add,
                        icon: const Icon(Icons.add, size: 17),
                        label: const Text('ثبت'))),
                const SizedBox(height: 8),
                if (data.isEmpty)
                  const EmptyView(
                    title: 'ضمانت‌نامه‌ای ثبت نشده',
                    subtitle:
                        'برای هر تضمین بانکی یا بیمه‌ای، شماره، مبلغ و سررسید را ثبت کنید.',
                    icon: Icons.shield_outlined,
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
                                  child: Text(entry.typeLabel,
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
                            Text('شماره ${entry.number} · ${entry.issuer}',
                                style: const TextStyle(
                                    fontSize: 11, color: muted)),
                            const SizedBox(height: 6),
                            Text('مبلغ: ' + tomanLabel(entry.amountRial),
                                style: const TextStyle(
                                    color: champagne,
                                    fontWeight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(
                                'صدور: ${jalaliLabel(entry.issueDate)} · '
                                'سررسید: ${jalaliLabel(entry.expiryDate)}',
                                style: const TextStyle(
                                    fontSize: 11, color: muted)),
                            Text('مرجع: ${entry.basisRef}',
                                style: const TextStyle(
                                    fontSize: 11, color: muted)),
                            if (entry.isExpired(now))
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Text(
                                    'سررسید گذشته است؛ وضعیت را تعیین کنید.',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFFFB1A4))),
                              )
                            else if (entry.expiresWithin(now))
                              const Padding(
                                padding: EdgeInsets.only(top: 6),
                                child: Text(
                                    'کمتر از ۳۰ روز تا سررسید باقی است.',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFFFFC0A4))),
                              ),
                            if (entry.statusNote.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text('توضیح وضعیت: ${entry.statusNote}',
                                    style: const TextStyle(
                                        fontSize: 11, color: muted)),
                              ),
                            if (entry.active)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: PopupMenuButton<String>(
                                  tooltip: 'مدیریت ضمانت‌نامه',
                                  icon: const Icon(Icons.more_vert,
                                      color: champagne),
                                  onSelected: (action) =>
                                      _decide(entry, action),
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(
                                        value: 'RELEASED',
                                        child: Text('ثبت آزادسازی')),
                                    PopupMenuItem(
                                        value: 'CLAIMED',
                                        child: Text('ثبت ضبط')),
                                  ],
                                ),
                              ),
                          ]),
                    ),
                  ),
                const SizedBox(height: 14),
                const Text(
                  'وضعیت «آزادشده» یا «ضبط‌شده» تأیید بانک/کارفرما نیست؛ '
                  'فقط رکورد داخلی شماست. اسناد اصل ضمانت‌نامه را '
                  'خارج از برنامه نگهداری کنید.',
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
        label: const Text('ضمانت‌نامه جدید'),
      ),
    );
  }
}
