import 'package:flutter/material.dart';
import '../core/brand.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/enterprise_store.dart';
import '../data/offline_store.dart';
import 'budget_tab.dart';
import '../enterprise/enterprise_model.dart';
import '../inventory/inventory_model.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

class _EnterpriseData {
  const _EnterpriseData({
    required this.tenders,
    required this.clients,
    required this.interactions,
    required this.opportunities,
    required this.risks,
    required this.legal,
    required this.assets,
    required this.usages,
    required this.rates,
    required this.fxContracts,
    required this.approvals,
    required this.statements,
    required this.contracts,
  });
  final List<Map<String, Object?>> tenders,
      clients,
      interactions,
      opportunities,
      risks,
      legal,
      assets,
      usages,
      rates,
      fxContracts,
      approvals,
      statements,
      contracts;
}

/// Offline enterprise workspace. Every list and form writes to SQLite; no
/// screen here is a mock. Portal accounts, AI analysis and field sync are
/// intentionally absent until their server infrastructure exists.
class EnterpriseCenterScreen extends StatefulWidget {
  const EnterpriseCenterScreen(
      {super.key, required this.store, required this.company});
  final OfflineStore store;
  final Map<String, Object?> company;
  @override
  State<EnterpriseCenterScreen> createState() => _EnterpriseCenterScreenState();
}

class _EnterpriseCenterScreenState extends State<EnterpriseCenterScreen> {
  late Future<_EnterpriseData> future;
  int get companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = _fetch();

  Future<_EnterpriseData> _fetch() async {
    await widget.store.seedCurrencies();
    final results = await Future.wait([
      widget.store.tenders(companyId),
      widget.store.crmClients(companyId),
      widget.store.crmInteractions(companyId),
      widget.store.crmOpportunities(companyId),
      widget.store.risks(companyId),
      widget.store.legalCases(companyId),
      widget.store.fleetAssets(companyId),
      widget.store.fleetUsages(companyId),
      widget.store.fxRates(companyId),
      widget.store.fxContracts(companyId),
      widget.store.approvalRequests(companyId),
      widget.store.statementsForApproval(companyId),
      widget.store.contracts(companyId),
    ]);
    List<Map<String, Object?>> list(int index) =>
        (results[index] as List).cast<Map<String, Object?>>();
    return _EnterpriseData(
      tenders: list(0),
      clients: list(1),
      interactions: list(2),
      opportunities: list(3),
      risks: list(4),
      legal: list(5),
      assets: list(6),
      usages: list(7),
      rates: list(8),
      fxContracts: list(9),
      approvals: list(10),
      statements: list(11),
      contracts: list(12),
    );
  }

  Future<void> _open(Widget sheet) async {
    final saved = await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => sheet);
    if (saved == true && mounted) setState(_load);
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    try {
      await action();
      if (mounted) {
        setState(_load);
        showFeedback(context, message);
      }
    } catch (error) {
      if (mounted) showFeedback(context, 'عملیات انجام نشد: $error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 8,
        child: Scaffold(
          appBar: AppBar(
            title: const Text(productNameFa),
            bottom: const TabBar(isScrollable: true, tabs: [
              Tab(text: 'مناقصات'),
              Tab(text: 'مشتریان'),
              Tab(text: 'ریسک'),
              Tab(text: 'حقوقی'),
              Tab(text: 'ناوگان'),
              Tab(text: 'ارزی'),
              Tab(text: 'تأییدها'),
              Tab(text: 'بودجه'),
            ]),
          ),
          body: FutureBuilder<_EnterpriseData>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('خواندن مرکز سازمانی انجام نشد: ${snapshot.error}',
                      textAlign: TextAlign.center),
                ));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              return TabBarView(children: [
                _tendersTab(data),
                _crmTab(data),
                _riskTab(data),
                _legalTab(data),
                _fleetTab(data),
                _fxTab(data),
                _approvalsTab(data),
                BudgetTab(
                  store: widget.store,
                  company: widget.company,
                  contracts: data.contracts,
                ),
              ]);
            },
          ),
        ),
      );

  Widget _tendersTab(_EnterpriseData data) {
    final submitted =
        data.tenders.where((row) => row['status'] == 'SUBMITTED').length;
    final won = data.tenders.where((row) => row['status'] == 'WON').length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
      children: [
        VipCard(
            child: Text(
                '${data.tenders.length} فرصت • $submitted ارسال‌شده • $won برنده\n'
                'برنده‌شدن، قرارداد واقعی با مبلغ پیشنهادی می‌سازد و به همان مناقصه متصل می‌شود.',
                style: const TextStyle(height: 1.7))),
        const SizedBox(height: 12),
        FilledButton.icon(
            onPressed: () =>
                _open(_TenderSheet(store: widget.store, companyId: companyId)),
            icon: const Icon(Icons.gavel_outlined),
            label: const Text('ثبت مناقصه جدید')),
        const SizedBox(height: 16),
        if (data.tenders.isEmpty)
          const EmptyView(
              title: 'مناقصه‌ای ثبت نشده',
              subtitle: 'فرصت‌های مناقصه را با برآورد، پیشنهاد و ضمانت ثبت کنید.',
              icon: Icons.gavel_outlined),
        for (final row in data.tenders)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VipCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(row['title'].toString(),
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold))),
                      _StatusPill(
                          text: TenderStatus.byCode(row['status'].toString())
                                  ?.title ??
                              row['status'].toString(),
                          good: row['status'] == 'WON',
                          bad: row['status'] == 'LOST'),
                    ]),
                    const SizedBox(height: 4),
                    Text(
                        '${row['tender_no']} • ${row['client_name']} • مهلت ${jalaliLabel(row['submission_deadline']?.toString())}',
                        style: const TextStyle(fontSize: 11, color: muted)),
                    const SizedBox(height: 6),
                    Text(
                        'برآورد: ${tomanLabel(row['estimated_cost_rial'] as int)} • پیشنهاد: ${tomanLabel(row['bid_price_rial'] as int)}',
                        style: const TextStyle(fontSize: 11)),
                    Text(
                        'حاشیه: ${tomanLabel(row['profit_rial'] as int)} • ریسک: ${row['risk_score']} (${riskLevelTitle(row['risk_score'] as int)})',
                        style: TextStyle(
                            fontSize: 11,
                            color: (row['profit_rial'] as int) < 0
                                ? champagne
                                : mint)),
                    if ((row['guarantee_amount_rial'] as int? ?? 0) > 0)
                      Text(
                          'ضمانت: ${tomanLabel(row['guarantee_amount_rial'] as int)} تا ${jalaliLabel(row['guarantee_expiry']?.toString())}',
                          style:
                              const TextStyle(fontSize: 11, color: muted)),
                    if (row['contract_id'] != null)
                      Text('قرارداد: ${row['contract_title']}',
                          style:
                              const TextStyle(fontSize: 11, color: mint)),
                    if ((row['result_reason'] ?? '').toString().isNotEmpty)
                      Text('نتیجه: ${row['result_reason']}',
                          style:
                              const TextStyle(fontSize: 11, color: muted)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, children: [
                      if (row['status'] == 'DRAFT') ...[
                        TextButton(
                            onPressed: () => _run(
                                () => widget.store.submitTender(
                                    companyId, row['id'] as int),
                                'مناقصه ارسال‌شده ثبت شد.'),
                            child: const Text('ارسال پیشنهاد')),
                        TextButton(
                            onPressed: () => _run(
                                () => widget.store.cancelTender(
                                    companyId, row['id'] as int),
                                'مناقصه لغو شد.'),
                            child: const Text('لغو')),
                      ],
                      if (row['status'] == 'SUBMITTED') ...[
                        TextButton(
                            onPressed: () =>
                                _winTender(row['id'] as int, row['title']),
                            child: const Text('برنده شدم → قرارداد')),
                        TextButton(
                            onPressed: () => _loseTender(row['id'] as int),
                            child: const Text('بازنده')),
                      ],
                    ]),
                  ]),
            ),
          ),
      ],
    );
  }

  Future<void> _winTender(int tenderId, Object? title) async {
    final contractNo = TextEditingController();
    late String start;
    start = isoDay(DateTime.now());
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('تبدیل مناقصه برنده به قرارداد'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: contractNo,
                decoration: const InputDecoration(labelText: 'شماره قرارداد *')),
            const SizedBox(height: 10),
            JalaliDateField(
                label: 'تاریخ شروع قرارداد',
                value: start,
                onChanged: (value) {
                  if (value != null) setDialogState(() => start = value);
                }),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('ایجاد قرارداد')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
        () => widget.store.winTender(companyId, tenderId,
            contractNo: contractNo.text, startDate: start),
        'قرارداد از مناقصه ساخته شد.');
  }

  Future<void> _loseTender(int tenderId) async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ثبت نتیجه بازنده'),
        content: TextField(
            controller: reason,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'دلیل نتیجه *')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ثبت')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
        () => widget.store.loseTender(companyId, tenderId,
            reason: reason.text),
        'نتیجه مناقصه ثبت شد.');
  }

  Widget _crmTab(_EnterpriseData data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          VBox(
              text:
                  '${data.clients.length} مشتری • ${data.opportunities.length} فرصت تجاری • ${data.interactions.length} تعامل ثبت‌شده'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () =>
                    _open(_ClientSheet(store: widget.store, companyId: companyId)),
                icon: const Icon(Icons.person_add_alt_outlined),
                label: const Text('مشتری جدید')),
          ]),
          const SizedBox(height: 18),
          const SectionHeading('مشتریان'),
          const SizedBox(height: 8),
          if (data.clients.isEmpty)
            const EmptyView(
                title: 'مشتری ثبت نشده',
                subtitle: 'کارفرمایان و مشتریان را با اعتبار و سابقه ثبت کنید.',
                icon: Icons.people_outline),
          for (final client in data.clients)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: VipCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text(client['name'].toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        _StatusPill(
                            text: 'اعتبار ${client['credit_rating']}/۵',
                            good: (client['credit_rating'] as int) >= 4),
                      ]),
                      Text(
                          '${client['interaction_count']} تعامل • ${client['opportunity_count']} فرصت • آخرین تماس ${jalaliLabel(client['last_contact']?.toString())}',
                          style: const TextStyle(fontSize: 11, color: muted)),
                      if ((client['phone'] ?? '').toString().isNotEmpty)
                        Text('تلفن: ${client['phone']}',
                            style:
                                const TextStyle(fontSize: 11, color: muted)),
                      Wrap(spacing: 4, children: [
                        TextButton(
                            onPressed: () => _open(_InteractionSheet(
                                store: widget.store,
                                companyId: companyId,
                                clientId: client['id'] as int,
                                clientName: client['name'].toString())),
                            child: const Text('ثبت تعامل')),
                        TextButton(
                            onPressed: () => _open(_OpportunitySheet(
                                store: widget.store,
                                companyId: companyId,
                                clientId: client['id'] as int,
                                clientName: client['name'].toString())),
                            child: const Text('فرصت جدید')),
                      ]),
                    ]),
              ),
            ),
          const SizedBox(height: 16),
          const SectionHeading('فرصت‌های تجاری'),
          const SizedBox(height: 8),
          if (data.opportunities.isEmpty)
            const Text('فرصتی ثبت نشده است.',
                style: TextStyle(color: muted, fontSize: 12)),
          for (final opportunity in data.opportunities)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: VipCard(
                padding: const EdgeInsets.all(13),
                child: Row(children: [
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(opportunity['title'].toString(),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                            '${opportunity['client_name']} • ${tomanLabel(opportunity['estimated_value_rial'] as int)} • ${OpportunityStage.byCode(opportunity['stage'].toString())?.title ?? opportunity['stage']}',
                            style: const TextStyle(fontSize: 11, color: muted)),
                        if (opportunity['contract_id'] != null)
                          const Text('تبدیل‌شده به قرارداد',
                              style: TextStyle(fontSize: 11, color: mint)),
                      ])),
                  if (opportunity['stage'] != 'WON')
                    TextButton(
                        onPressed: () => _convertOpportunity(opportunity),
                        child: const Text('تبدیل به قرارداد')),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          const SectionHeading('آخرین تعامل‌ها'),
          const SizedBox(height: 8),
          for (final interaction in data.interactions.take(12))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.history_edu_outlined, color: champagne),
              title: Text(
                  '${interaction['client_name']} — ${CrmChannel.byCode(interaction['channel'].toString())?.title ?? interaction['channel']}',
                  style: const TextStyle(fontSize: 12)),
              subtitle: Text(
                  '${interaction['summary']} • ${jalaliLabel(interaction['occurred_on']?.toString())}',
                  style: const TextStyle(fontSize: 11)),
              trailing: (interaction['follow_up_on'] != null &&
                      (interaction['is_done'] as int) == 0)
                  ? TextButton(
                      onPressed: () => _run(
                          () => widget.store.completeFollowUp(
                              companyId, interaction['id'] as int),
                          'پیگیری انجام شد.'),
                      child: const Text('انجام شد'))
                  : null,
            ),
        ],
      );

  Future<void> _convertOpportunity(Map<String, Object?> opportunity) async {
    final contractNo = TextEditingController();
    late String start;
    start = isoDay(DateTime.now());
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('تبدیل فرصت به قرارداد'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: contractNo,
                decoration: const InputDecoration(labelText: 'شماره قرارداد *')),
            const SizedBox(height: 10),
            JalaliDateField(
                label: 'تاریخ شروع',
                value: start,
                onChanged: (value) {
                  if (value != null) setDialogState(() => start = value);
                }),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('ایجاد قرارداد')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
        () => widget.store.convertOpportunity(companyId,
            opportunity['id'] as int,
            contractNo: contractNo.text, startDate: start),
        'فرصت تجاری به قرارداد تبدیل شد.');
  }

  Widget _riskTab(_EnterpriseData data) {
    final critical = data.risks.where((row) => (row['score'] as int) >= 15).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
      children: [
        VBox(
            text:
                '${data.risks.length} ریسک ثبت‌شده • $critical ریسک بحرانی (امتیاز ۱۵ و بالاتر)'),
        const SizedBox(height: 10),
        FilledButton.icon(
            onPressed: () => _open(_RiskSheet(
                store: widget.store,
                companyId: companyId,
                contracts: data.contracts)),
            icon: const Icon(Icons.warning_amber_rounded),
            label: const Text('ثبت ریسک جدید')),
        const SizedBox(height: 16),
        for (final risk in data.risks)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: VipCard(
              padding: const EdgeInsets.all(13),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(risk['title'].toString(),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold))),
                      _StatusPill(
                          text:
                              '${risk['score']} • ${riskLevelTitle(risk['score'] as int)}',
                          bad: (risk['score'] as int) >= 15,
                          good: (risk['score'] as int) < 8),
                    ]),
                    Text(
                        '${risk['contract_title']} • ${RiskCategory.byCode(risk['category'].toString())?.title ?? risk['category']} • احتمال ${risk['probability']} × اثر ${risk['impact']}',
                        style: const TextStyle(fontSize: 11, color: muted)),
                    if ((risk['owner'] ?? '').toString().isNotEmpty)
                      Text('مسئول کنترل: ${risk['owner']}',
                          style: const TextStyle(fontSize: 11)),
                    if ((risk['mitigation'] ?? '').toString().isNotEmpty)
                      Text('اقدام پیشگیرانه: ${risk['mitigation']}',
                          style: const TextStyle(fontSize: 11, color: muted)),
                    Text(
                        'وضعیت: ${RiskStatus.byCode(risk['status'].toString())?.title ?? risk['status']} • اثر واقعی: ${tomanLabel(risk['actual_cost_rial'] as int)} / ${risk['actual_delay_days']} روز',
                        style: const TextStyle(fontSize: 11, color: muted)),
                    if (risk['status'] == 'OPEN')
                      Wrap(spacing: 4, children: [
                        TextButton(
                            onPressed: () => _setRisk(risk, 'MITIGATED'),
                            child: const Text('کاهش یافت')),
                        TextButton(
                            onPressed: () => _setRisk(risk, 'OCCURRED'),
                            child: const Text('رخ داد')),
                        TextButton(
                            onPressed: () => _setRisk(risk, 'CLOSED'),
                            child: const Text('بستن')),
                      ]),
                  ]),
            ),
          ),
      ],
    );
  }

  Future<void> _setRisk(Map<String, Object?> risk, String status) =>
      _run(
          () => widget.store.updateRisk(companyId, risk['id'] as int,
              status: status,
              actualCostRial: risk['actual_cost_rial'] as int,
              actualDelayDays: risk['actual_delay_days'] as int),
          'وضعیت ریسک به‌روزرسانی شد.');

  Widget _legalTab(_EnterpriseData data) {
    final claimed = data.legal.fold<int>(
        0, (sum, row) => sum + (row['amount_claimed_rial'] as int));
    final open = data.legal
        .where((row) => row['status'] == 'OPEN' || row['status'] == 'IN_PROGRESS')
        .length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
      children: [
        VBox(
            text:
                '$open پرونده باز • مجموع مطالبات مورد اختلاف ${tomanLabel(claimed)}'),
        const SizedBox(height: 10),
        FilledButton.icon(
            onPressed: () => _open(_LegalSheet(
                store: widget.store,
                companyId: companyId,
                contracts: data.contracts)),
            icon: const Icon(Icons.balance_outlined),
            label: const Text('ثبت پرونده حقوقی')),
        const SizedBox(height: 16),
        for (final item in data.legal)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: VipCard(
              padding: const EdgeInsets.all(13),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text(item['title'].toString(),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold))),
                      _StatusPill(
                          text: LegalStatus.byCode(item['status'].toString())
                                  ?.title ??
                              item['status'].toString(),
                          good: item['status'] == 'SETTLED'),
                    ]),
                    Text(
                        '${LegalKind.byCode(item['kind'].toString())?.title ?? item['kind']} • ${item['counterparty']} • ${item['contract_title']}',
                        style: const TextStyle(fontSize: 11, color: muted)),
                    Text(
                        'ادعا: ${tomanLabel(item['amount_claimed_rial'] as int)} • بازپرداخت انتظاری: ${tomanLabel(item['expected_recovery_rial'] as int)}',
                        style: const TextStyle(fontSize: 11)),
                    Text(
                        'شروع: ${jalaliLabel(item['opened_on']?.toString())} • مهلت: ${jalaliLabel(item['deadline_on']?.toString())}',
                        style: const TextStyle(fontSize: 11, color: muted)),
                    if ((item['description'] ?? '').toString().isNotEmpty)
                      Text(item['description'].toString(),
                          maxLines: 2,
                          style:
                              const TextStyle(fontSize: 11, color: muted)),
                    if (item['status'] == 'OPEN' || item['status'] == 'IN_PROGRESS')
                      Wrap(spacing: 4, children: [
                        if (item['status'] == 'OPEN')
                          TextButton(
                              onPressed: () => _run(
                                  () => widget.store.updateLegalStatus(
                                      companyId, item['id'] as int,
                                      'IN_PROGRESS'),
                                  'پرونده در جریان ثبت شد.'),
                              child: const Text('در جریان')),
                        TextButton(
                            onPressed: () => _run(
                                () => widget.store.updateLegalStatus(
                                    companyId, item['id'] as int, 'SETTLED'),
                                'پرونده تسویه شد.'),
                            child: const Text('تسویه')),
                        TextButton(
                            onPressed: () => _run(
                                () => widget.store.updateLegalStatus(
                                    companyId, item['id'] as int, 'CLOSED'),
                                'پرونده بسته شد.'),
                            child: const Text('بستن')),
                      ]),
                  ]),
            ),
          ),
      ],
    );
  }

  Widget _fleetTab(_EnterpriseData data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          const VBox(
              text:
                  'هر کارکرد ثبت‌شده، هزینه واقعی پروژه (اجاره تجهیزات) می‌سازد و در دفتر کل ثبت می‌شود؛ خروج کالا از انبار هزینـه دوباره نمی‌سازد.'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => _open(
                    _FleetAssetSheet(store: widget.store, companyId: companyId)),
                icon: const Icon(Icons.add_road_outlined),
                label: const Text('ماشین/تجهیز جدید')),
            OutlinedButton.icon(
                onPressed: data.assets.isEmpty
                    ? null
                    : () => _open(_FleetUsageSheet(
                        store: widget.store,
                        companyId: companyId,
                        assets: data.assets,
                        contracts: data.contracts)),
                icon: const Icon(Icons.timer_outlined),
                label: const Text('ثبت کارکرد')),
          ]),
          const SizedBox(height: 16),
          if (data.assets.isEmpty)
            const EmptyView(
                title: 'ناوگانی ثبت نشده',
                subtitle: 'خودرو، ماشین‌آلات و تجهیزات را با نرخ ساعتی ثبت کنید.',
                icon: Icons.local_shipping_outlined),
          for (final asset in data.assets)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: VipCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text(
                                '${asset['name']} (${asset['code']})',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        Text(
                            FleetOwnership.byCode(asset['ownership'].toString())
                                    ?.title ??
                                '',
                            style: const TextStyle(
                                fontSize: 11, color: champagne)),
                      ]),
                      Text(
                          '${FleetKind.byCode(asset['kind'].toString())?.title ?? ''} • نرخ ساعتی ${tomanLabel(asset['hourly_cost_rial'] as int)}',
                          style: const TextStyle(fontSize: 11, color: muted)),
                      Text(
                          'کارکرد ${quantityLabel(asset['total_hours_milli'] as int)} ساعت • هزینه ثبت‌شده ${tomanLabel(asset['total_cost_rial'] as int)}',
                          style: const TextStyle(fontSize: 11, color: mint)),
                    ]),
              ),
            ),
          const SizedBox(height: 14),
          const SectionHeading('آخرین کارکردها'),
          const SizedBox(height: 8),
          for (final usage in data.usages.take(15))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_outlined, color: champagne),
              title: Text(
                  '${usage['asset_name']} • ${quantityLabel(usage['hours_milli'] as int)} ساعت',
                  style: const TextStyle(fontSize: 12)),
              subtitle: Text(
                  '${usage['contract_title']} • ${jalaliLabel(usage['work_date']?.toString())} • هزینه ${tomanLabel(usage['recognized_cost_rial'] as int)}',
                  style: const TextStyle(fontSize: 11)),
            ),
        ],
      );

  Widget _fxTab(_EnterpriseData data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          const VBox(
              text:
                  'نرخ ارز با تاریخ و منبع ثبت می‌شود. معادل ریالی و سود/زیان تسعیر فقط از همین نرخ‌ها محاسبه می‌شود و به‌صورت خودکار در دفتر کل ثبت نمی‌شود.'),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => _open(
                    _FxRateSheet(store: widget.store, companyId: companyId)),
                icon: const Icon(Icons.currency_exchange_outlined),
                label: const Text('ثبت نرخ ارز')),
            OutlinedButton.icon(
                onPressed: data.contracts.isEmpty
                    ? null
                    : () => _open(_FxContractSheet(
                        store: widget.store,
                        companyId: companyId,
                        contracts: data.contracts,
                        rates: data.rates)),
                icon: const Icon(Icons.public_outlined),
                label: const Text('قرارداد ارزی')),
          ]),
          const SizedBox(height: 16),
          const SectionHeading('قراردادهای ارزی'),
          const SizedBox(height: 8),
          if (data.fxContracts.isEmpty)
            const Text('قرارداد ارزی ثبت نشده است.',
                style: TextStyle(color: muted, fontSize: 12)),
          for (final row in data.fxContracts)
            Builder(builder: (context) {
              final decimals = (row['decimals'] as int?) ?? 2;
              final booking = fxValueRial(
                  foreignMinor: row['foreign_amount_minor'] as int,
                  rateRial: row['booking_rate_rial'] as int,
                  decimals: decimals);
              final currentRate = (row['current_rate_rial'] as int?) ??
                  (row['booking_rate_rial'] as int);
              final current = fxValueRial(
                  foreignMinor: row['foreign_amount_minor'] as int,
                  rateRial: currentRate,
                  decimals: decimals);
              final gain = current - booking;
              return Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: VipCard(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            '${row['contract_title']} • ${row['currency_code']}',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                            'مبلغ ارزی: ${quantityLabel(row['foreign_amount_minor'] as int)} ${row['currency_code']} • نرخ ثبت: ${tomanLabel(row['booking_rate_rial'] as int)}',
                            style:
                                const TextStyle(fontSize: 11, color: muted)),
                        Text(
                            'معادل ثبت: ${tomanLabel(booking)} • معادل جاری: ${tomanLabel(current)}',
                            style: const TextStyle(fontSize: 11)),
                        Text(
                            '${gain >= 0 ? 'سود' : 'زیان'} تسعیر: ${tomanLabel(gain.abs())}',
                            style: TextStyle(
                                fontSize: 11,
                                color: gain >= 0 ? mint : champagne)),
                      ]),
                ),
              );
            }),
          const SizedBox(height: 14),
          const SectionHeading('نرخ‌های ثبت‌شده'),
          const SizedBox(height: 8),
          for (final rate in data.rates.take(12))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.price_change_outlined, color: champagne),
              title: Text(
                  '${rate['currency_code']} — ${tomanLabel(rate['rate_rial'] as int)}',
                  style: const TextStyle(fontSize: 12)),
              subtitle: Text(
                  '${jalaliLabel(rate['rate_date']?.toString())} • منبع: ${(rate['source'] ?? 'ثبت دستی')}',
                  style: const TextStyle(fontSize: 11)),
            ),
        ],
      );

  Widget _approvalsTab(_EnterpriseData data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          const VBox(
              text:
                  'گردش تأیید داخلی چندمرحله‌ای با ثبت هویت، زمان و علت. تأیید نهایی صورت‌وضعیت، وضعیت آن را APPROVED می‌کند و تغییر مبالغ آن را SQLite قفل می‌کند. این امضا، امضای الکترونیکی دارای گواهی حقوقی نیست.'),
          const SizedBox(height: 10),
          FilledButton.icon(
              onPressed: data.statements.isEmpty
                  ? null
                  : () => _open(_ApprovalSheet(
                      store: widget.store,
                      companyId: companyId,
                      statements: data.statements)),
              icon: const Icon(Icons.approval_outlined),
              label: const Text('گردش تأیید صورت‌وضعیت')),
          const SizedBox(height: 16),
          if (data.approvals.isEmpty)
            const EmptyView(
                title: 'درخواست تأییدی ثبت نشده',
                subtitle:
                    'برای صورت‌وضعیت قرارداد، زنجیره تأیید دو یا چندمرحله‌ای بسازید.',
                icon: Icons.approval_outlined),
          for (final request in data.approvals)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: VipCard(
                padding: const EdgeInsets.all(13),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text(request['title'].toString(),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        _StatusPill(
                            text: ApprovalStatus.byCode(
                                        request['status'].toString())
                                    ?.title ??
                                request['status'].toString(),
                            good: request['status'] == 'APPROVED',
                            bad: request['status'] == 'REJECTED'),
                      ]),
                      Text(
                          '${ApprovalEntity.byCode(request['entity_type'].toString())?.title ?? request['entity_type']} • ${request['approved_count']}/${request['step_count']} مرحله',
                          style: const TextStyle(fontSize: 11, color: muted)),
                      if (request['status'] == 'PENDING')
                        TextButton(
                            onPressed: () => _decideApproval(request),
                            child: const Text('بررسی مراحل')),
                    ]),
              ),
            ),
        ],
      );

  Future<void> _decideApproval(Map<String, Object?> request) async {
    final steps = await widget.store.approvalSteps(request['id'] as int);
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(request['title'].toString(),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            for (final step in steps)
              ListTile(
                dense: true,
                leading: Icon(
                    step['status'] == 'APPROVED'
                        ? Icons.check_circle_outline
                        : step['status'] == 'REJECTED'
                            ? Icons.cancel_outlined
                            : Icons.radio_button_unchecked,
                    color: step['status'] == 'APPROVED'
                        ? mint
                        : step['status'] == 'REJECTED'
                            ? champagne
                            : muted),
                title: Text('مرحله ${step['step_no']} — ${step['approver_name']}',
                    style: const TextStyle(fontSize: 12)),
                subtitle: step['substitute_name'] != null
                    ? Text('جانشین: ${step['substitute_name']}',
                        style: const TextStyle(fontSize: 11))
                    : null,
                trailing: step['status'] == 'PENDING'
                    ? Wrap(spacing: 2, children: [
                        TextButton(
                            onPressed: () async {
                              Navigator.pop(sheetContext);
                              await _decide(request, step, true);
                            },
                            child: const Text('تأیید')),
                        TextButton(
                            onPressed: () async {
                              Navigator.pop(sheetContext);
                              await _decide(request, step, false);
                            },
                            child: const Text('رد')),
                      ])
                    : null,
              ),
          ]),
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  Future<void> _decide(Map<String, Object?> request,
      Map<String, Object?> step, bool approve) async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(approve ? 'تأیید مرحله' : 'رد درخواست'),
        content: TextField(
            controller: note,
            maxLines: 2,
            decoration: InputDecoration(
                labelText: approve ? 'یادداشت (اختیاری)' : 'علت رد *')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('ثبت تصمیم')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
        () => widget.store.decideApprovalStep(companyId, request['id'] as int,
            step['step_no'] as int,
            approve: approve,
            approverName: step['approver_name'].toString(),
            note: note.text),
        approve ? 'مرحله تأیید ثبت شد.' : 'رد درخواست ثبت شد.');
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.text, this.good = false, this.bad = false});
  final String text;
  final bool good, bad;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
            color: (good ? mint : bad ? champagne : muted).withValues(alpha: .14),
            borderRadius: BorderRadius.circular(20)),
        child: Text(text,
            style: TextStyle(
                fontSize: 10,
                color: good ? mint : bad ? champagne : muted,
                fontWeight: FontWeight.w700)),
      );
}

class VBox extends StatelessWidget {
  const VBox({super.key, required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => VipCard(
        child: Text(text,
            style: const TextStyle(fontSize: 12, height: 1.7, color: ivory)),
      );
}

class _SheetShell extends StatelessWidget {
  const _SheetShell({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),
                  child,
                ]),
          ),
        ),
      );
}

mixin _SaveMixin<T extends StatefulWidget> on State<T> {
  bool saving = false;

  Future<void> runSave(Future<void> Function() action) async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await action();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        showFeedback(context, 'ذخیره انجام نشد: $error', error: true);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
}

class _TenderSheet extends StatefulWidget {
  const _TenderSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_TenderSheet> createState() => _TenderSheetState();
}

class _TenderSheetState extends State<_TenderSheet> with _SaveMixin {
  final tenderNo = TextEditingController();
  final title = TextEditingController();
  final client = TextEditingController();
  final estimate = TextEditingController();
  final bid = TextEditingController();
  final guarantee = TextEditingController();
  final riskNotes = TextEditingController();
  late String deadline;
  String? guaranteeExpiry;
  int riskScore = 30;

  @override
  void initState() {
    super.initState();
    deadline = isoDay(DateTime.now().add(const Duration(days: 30)));
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'ثبت مناقصه',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final field in [
            (tenderNo, 'شماره مناقصه *'),
            (title, 'عنوان مناقصه *'),
            (client, 'کارفرما / دستگاه برگزارکننده *'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                  controller: field.$1,
                  decoration: InputDecoration(labelText: field.$2)),
            ),
          JalaliDateField(
              label: 'مهلت ارسال پیشنهاد',
              value: deadline,
              onChanged: (value) {
                if (value != null) setState(() => deadline = value);
              }),
          const SizedBox(height: 10),
          TextField(
              controller: estimate,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'برآورد هزینه اجرا (تومان) *')),
          const SizedBox(height: 10),
          TextField(
              controller: bid,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'قیمت پیشنهادی (تومان) *')),
          const SizedBox(height: 10),
          TextField(
              controller: guarantee,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'مبلغ ضمانت‌نامه شرکت (تومان)')),
          const SizedBox(height: 6),
          JalaliDateField(
              label: 'سررسید ضمانت‌نامه (در صورت وجود)',
              value: guaranteeExpiry,
              onChanged: (value) => setState(() => guaranteeExpiry = value)),
          const SizedBox(height: 6),
          Text('امتیاز ریسک: $riskScore (${riskLevelTitle(riskScore)})'),
          Slider(
              value: riskScore.toDouble(),
              min: 0,
              max: 100,
              divisions: 20,
              label: '$riskScore',
              onChanged: (value) => setState(() => riskScore = value.round())),
          TextField(
              controller: riskNotes,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'یادداشت ریسک (اختیاری)')),
          const SizedBox(height: 16),
          FilledButton.icon(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        final estimated =
                            tomanToRial(estimate.text, allowZero: false);
                        final bidRial = tomanToRial(bid.text, allowZero: false);
                        if (estimated == null || bidRial == null) {
                          throw ArgumentError('مبالغ را صحیح وارد کنید.');
                        }
                        final guaranteeRial = guarantee.text.trim().isEmpty
                            ? 0
                            : tomanToRial(guarantee.text, allowZero: true);
                        if (guaranteeRial == null) {
                          throw ArgumentError('مبلغ ضمانت معتبر نیست.');
                        }
                        await widget.store.addTender(widget.companyId,
                            tenderNo: tenderNo.text,
                            title: title.text,
                            clientName: client.text,
                            deadline: deadline,
                            estimatedCostRial: estimated,
                            bidPriceRial: bidRial,
                            guaranteeRial: guaranteeRial,
                            guaranteeExpiry: guaranteeExpiry,
                            riskScore: riskScore,
                            riskNotes: riskNotes.text);
                      }),
              icon: const Icon(Icons.check),
              label: Text(saving ? 'در حال ذخیره...' : 'ثبت مناقصه')),
        ]),
      );
}

class _ClientSheet extends StatefulWidget {
  const _ClientSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_ClientSheet> createState() => _ClientSheetState();
}

class _ClientSheetState extends State<_ClientSheet> with _SaveMixin {
  final name = TextEditingController();
  final phone = TextEditingController();
  final email = TextEditingController();
  final notes = TextEditingController();
  String kind = 'COMPANY';
  int rating = 3;

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'مشتری جدید',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'نام مشتری/کارفرما *')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'نوع'),
              items: const [
                DropdownMenuItem(value: 'COMPANY', child: Text('شرکت')),
                DropdownMenuItem(value: 'GOVERNMENT', child: Text('دستگاه دولتی')),
                DropdownMenuItem(value: 'INDIVIDUAL', child: Text('شخص')),
              ],
              onChanged: (value) => setState(() => kind = value ?? 'COMPANY')),
          const SizedBox(height: 10),
          TextField(
              controller: phone,
              decoration:
                  const InputDecoration(labelText: 'تلفن (اختیاری)')),
          const SizedBox(height: 10),
          TextField(
              controller: email,
              decoration:
                  const InputDecoration(labelText: 'ایمیل (اختیاری)')),
          const SizedBox(height: 8),
          Text('اعتبار مشتری: $rating از ۵'),
          Slider(
              value: rating.toDouble(),
              min: 0,
              max: 5,
              divisions: 5,
              onChanged: (value) => setState(() => rating = value.round())),
          TextField(
              controller: notes,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'یادداشت (اختیاری)')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() => widget.store.addClient(widget.companyId,
                      name: name.text,
                      kind: kind,
                      phone: phone.text,
                      email: email.text,
                      creditRating: rating,
                      notes: notes.text)),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت مشتری')),
        ]),
      );
}

class _InteractionSheet extends StatefulWidget {
  const _InteractionSheet(
      {required this.store,
      required this.companyId,
      required this.clientId,
      required this.clientName});
  final OfflineStore store;
  final int companyId, clientId;
  final String clientName;
  @override
  State<_InteractionSheet> createState() => _InteractionSheetState();
}

class _InteractionSheetState extends State<_InteractionSheet> with _SaveMixin {
  final summary = TextEditingController();
  late String date;
  String? followUp;
  String channel = 'CALL';

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'تعامل با ${widget.clientName}',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
              initialValue: channel,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'نوع تعامل'),
              items: [
                for (final item in CrmChannel.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) => setState(() => channel = value ?? 'CALL')),
          const SizedBox(height: 10),
          JalaliDateField(
              label: 'تاریخ',
              value: date,
              onChanged: (value) {
                if (value != null) setState(() => date = value);
              }),
          const SizedBox(height: 10),
          TextField(
              controller: summary,
              maxLines: 3,
              decoration:
                  const InputDecoration(labelText: 'خلاصه مذاکره/تماس *')),
          const SizedBox(height: 6),
          JalaliDateField(
              label: 'یادآوری پیگیری (اختیاری)',
              value: followUp,
              onChanged: (value) => setState(() => followUp = value)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() => widget.store.addInteraction(
                      widget.companyId, widget.clientId,
                      date: date,
                      channel: channel,
                      summary: summary.text,
                      followUpOn: followUp)),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت تعامل')),
        ]),
      );
}

class _OpportunitySheet extends StatefulWidget {
  const _OpportunitySheet(
      {required this.store,
      required this.companyId,
      required this.clientId,
      required this.clientName});
  final OfflineStore store;
  final int companyId, clientId;
  final String clientName;
  @override
  State<_OpportunitySheet> createState() => _OpportunitySheetState();
}

class _OpportunitySheetState extends State<_OpportunitySheet> with _SaveMixin {
  final title = TextEditingController();
  final value = TextEditingController();
  final nextAction = TextEditingController();
  String stage = 'LEAD';

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'فرصت تجاری — ${widget.clientName}',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'عنوان فرصت *')),
          const SizedBox(height: 10),
          TextField(
              controller: value,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'ارزش تخمینی قرارداد (تومان) *')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: stage,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'مرحله'),
              items: [
                for (final item in OpportunityStage.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) => setState(() => stage = value ?? 'LEAD')),
          const SizedBox(height: 10),
          TextField(
              controller: nextAction,
              decoration:
                  const InputDecoration(labelText: 'اقدام بعدی (اختیاری)')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        final rial = tomanToRial(value.text, allowZero: false);
                        if (rial == null) {
                          throw ArgumentError('ارزش فرصت معتبر نیست.');
                        }
                        await widget.store.addOpportunity(
                            widget.companyId, widget.clientId,
                            title: title.text,
                            estimatedValueRial: rial,
                            stage: stage,
                            nextAction: nextAction.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت فرصت')),
        ]),
      );
}

class _RiskSheet extends StatefulWidget {
  const _RiskSheet(
      {required this.store,
      required this.companyId,
      required this.contracts});
  final OfflineStore store;
  final int companyId;
  final List<Map<String, Object?>> contracts;
  @override
  State<_RiskSheet> createState() => _RiskSheetState();
}

class _RiskSheetState extends State<_RiskSheet> with _SaveMixin {
  final title = TextEditingController();
  final owner = TextEditingController();
  final mitigation = TextEditingController();
  int? contractId;
  String category = 'FINANCIAL';
  int probability = 3, impact = 3;

  @override
  void initState() {
    super.initState();
    contractId = widget.contracts.isEmpty
        ? null
        : widget.contracts.first['id'] as int;
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'ثبت ریسک',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
              initialValue: contractId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'قرارداد مرتبط *'),
              items: [
                for (final contract in widget.contracts)
                  DropdownMenuItem(
                      value: contract['id'] as int,
                      child: Text(contract['title'].toString(),
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => contractId = value)),
          const SizedBox(height: 10),
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'عنوان ریسک *')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'دسته ریسک'),
              items: [
                for (final item in RiskCategory.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) =>
                  setState(() => category = value ?? 'FINANCIAL')),
          const SizedBox(height: 8),
          Text('احتمال: $probability • شدت اثر: $impact • امتیاز: '
              '${probability * impact} (${riskLevelTitle(probability * impact)})'),
          Slider(
              value: probability.toDouble(),
              min: 1,
              max: 5,
              divisions: 4,
              label: '$probability',
              onChanged: (value) => setState(() => probability = value.round())),
          Slider(
              value: impact.toDouble(),
              min: 1,
              max: 5,
              divisions: 4,
              label: '$impact',
              onChanged: (value) => setState(() => impact = value.round())),
          TextField(
              controller: owner,
              decoration:
                  const InputDecoration(labelText: 'مسئول کنترل ریسک')),
          const SizedBox(height: 10),
          TextField(
              controller: mitigation,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'اقدام پیشگیرانه / اصلاحی')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        if (contractId == null) {
                          throw ArgumentError('قرارداد را انتخاب کنید.');
                        }
                        await widget.store.addRisk(
                            widget.companyId, contractId!,
                            title: title.text,
                            category: category,
                            probability: probability,
                            impact: impact,
                            owner: owner.text,
                            mitigation: mitigation.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت ریسک')),
        ]),
      );
}

class _LegalSheet extends StatefulWidget {
  const _LegalSheet(
      {required this.store,
      required this.companyId,
      required this.contracts});
  final OfflineStore store;
  final int companyId;
  final List<Map<String, Object?>> contracts;
  @override
  State<_LegalSheet> createState() => _LegalSheetState();
}

class _LegalSheetState extends State<_LegalSheet> with _SaveMixin {
  final title = TextEditingController();
  final counterparty = TextEditingController();
  final claimed = TextEditingController();
  final recovery = TextEditingController();
  final description = TextEditingController();
  late String opened;
  String? deadline;
  String kind = 'CLAIM';
  int? contractId;

  @override
  void initState() {
    super.initState();
    opened = isoDay(DateTime.now());
    contractId = widget.contracts.isEmpty
        ? null
        : widget.contracts.first['id'] as int;
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'پرونده حقوقی / ادعا',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
              initialValue: contractId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'قرارداد مرتبط *'),
              items: [
                for (final contract in widget.contracts)
                  DropdownMenuItem(
                      value: contract['id'] as int,
                      child: Text(contract['title'].toString(),
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => contractId = value)),
          const SizedBox(height: 10),
          TextField(
              controller: title,
              decoration: const InputDecoration(labelText: 'عنوان پرونده *')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'نوع'),
              items: [
                for (final item in LegalKind.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) => setState(() => kind = value ?? 'CLAIM')),
          const SizedBox(height: 10),
          TextField(
              controller: counterparty,
              decoration:
                  const InputDecoration(labelText: 'طرف اختلاف *')),
          const SizedBox(height: 10),
          TextField(
              controller: claimed,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'مبلغ ادعا (تومان)')),
          const SizedBox(height: 10),
          TextField(
              controller: recovery,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'بازپرداخت انتظاری (تومان)')),
          const SizedBox(height: 10),
          JalaliDateField(
              label: 'تاریخ شروع',
              value: opened,
              onChanged: (value) {
                if (value != null) setState(() => opened = value);
              }),
          const SizedBox(height: 6),
          JalaliDateField(
              label: 'مهلت قانونی (اختیاری)',
              value: deadline,
              onChanged: (value) => setState(() => deadline = value)),
          const SizedBox(height: 10),
          TextField(
              controller: description,
              maxLines: 2,
              decoration:
                  const InputDecoration(labelText: 'شرح و مستندات')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        if (contractId == null) {
                          throw ArgumentError('قرارداد را انتخاب کنید.');
                        }
                        final claimedRial = claimed.text.trim().isEmpty
                            ? 0
                            : tomanToRial(claimed.text, allowZero: true);
                        final recoveryRial = recovery.text.trim().isEmpty
                            ? 0
                            : tomanToRial(recovery.text, allowZero: true);
                        if (claimedRial == null || recoveryRial == null) {
                          throw ArgumentError('مبالغ پرونده معتبر نیستند.');
                        }
                        await widget.store.addLegalCase(
                            widget.companyId, contractId!,
                            title: title.text,
                            kind: kind,
                            counterparty: counterparty.text,
                            amountClaimedRial: claimedRial,
                            expectedRecoveryRial: recoveryRial,
                            openedOn: opened,
                            deadlineOn: deadline,
                            description: description.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت پرونده')),
        ]),
      );
}

class _FleetAssetSheet extends StatefulWidget {
  const _FleetAssetSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_FleetAssetSheet> createState() => _FleetAssetSheetState();
}

class _FleetAssetSheetState extends State<_FleetAssetSheet> with _SaveMixin {
  final code = TextEditingController();
  final name = TextEditingController();
  final hourly = TextEditingController();
  final plate = TextEditingController();
  String kind = 'VEHICLE', ownership = 'OWNED';

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'ثبت ماشین / تجهیز',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: code,
              decoration: const InputDecoration(labelText: 'کد ناوگان *')),
          const SizedBox(height: 10),
          TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'نام *')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'نوع'),
              items: [
                for (final item in FleetKind.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) => setState(() => kind = value ?? 'VEHICLE')),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: ownership,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'مالکیت'),
              items: [
                for (final item in FleetOwnership.values)
                  DropdownMenuItem(value: item.code, child: Text(item.title)),
              ],
              onChanged: (value) =>
                  setState(() => ownership = value ?? 'OWNED')),
          const SizedBox(height: 10),
          TextField(
              controller: hourly,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'نرخ ساعتی کارکرد (تومان)')),
          const SizedBox(height: 10),
          TextField(
              controller: plate,
              decoration:
                  const InputDecoration(labelText: 'پلاک / شماره فنی')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        final rate = hourly.text.trim().isEmpty
                            ? 0
                            : tomanToRial(hourly.text, allowZero: true);
                        if (rate == null) {
                          throw ArgumentError('نرخ ساعتی معتبر نیست.');
                        }
                        await widget.store.addFleetAsset(widget.companyId,
                            code: code.text,
                            name: name.text,
                            kind: kind,
                            ownership: ownership,
                            hourlyCostRial: rate,
                            plateNo: plate.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت ناوگان')),
        ]),
      );
}

class _FleetUsageSheet extends StatefulWidget {
  const _FleetUsageSheet(
      {required this.store,
      required this.companyId,
      required this.assets,
      required this.contracts});
  final OfflineStore store;
  final int companyId;
  final List<Map<String, Object?>> assets, contracts;
  @override
  State<_FleetUsageSheet> createState() => _FleetUsageSheetState();
}

class _FleetUsageSheetState extends State<_FleetUsageSheet> with _SaveMixin {
  final hours = TextEditingController();
  final fuel = TextEditingController();
  final operator = TextEditingController();
  final note = TextEditingController();
  int? assetId, contractId;
  late String date;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
    assetId = widget.assets.first['id'] as int;
    contractId = widget.contracts.isEmpty
        ? null
        : widget.contracts.first['id'] as int;
  }

  @override
  Widget build(BuildContext context) {
    final asset = widget.assets.firstWhere((row) => row['id'] == assetId);
    final rate = asset['hourly_cost_rial'] as int;
    final hoursMilli = parseQuantityMilli(hours.text) ?? 0;
    final fuelRial = fuel.text.trim().isEmpty
        ? 0
        : (tomanToRial(fuel.text, allowZero: true) ?? 0);
    final preview = hoursMilli > 0
        ? fleetUsageCostRial(
            hoursMilli: hoursMilli, hourlyCostRial: rate, fuelCostRial: fuelRial)
        : 0;
    return _SheetShell(
      title: 'ثبت کارکرد ناوگان',
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<int>(
            initialValue: assetId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'ماشین/تجهیز'),
            items: [
              for (final row in widget.assets)
                DropdownMenuItem(
                    value: row['id'] as int,
                    child: Text(row['name'].toString(),
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => assetId = value)),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
            initialValue: contractId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'پروژه/قرارداد *'),
            items: [
              for (final row in widget.contracts)
                DropdownMenuItem(
                    value: row['id'] as int,
                    child: Text(row['title'].toString(),
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => contractId = value)),
        const SizedBox(height: 10),
        TextField(
            controller: hours,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration:
                const InputDecoration(labelText: 'ساعت کارکرد * (مثلاً 7.5)')),
        const SizedBox(height: 10),
        TextField(
            controller: fuel,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration:
                const InputDecoration(labelText: 'هزینه سوخت (تومان)')),
        const SizedBox(height: 10),
        JalaliDateField(
            label: 'تاریخ کارکرد',
            value: date,
            onChanged: (value) {
              if (value != null) setState(() => date = value);
            }),
        const SizedBox(height: 10),
        TextField(
            controller: operator,
            decoration: const InputDecoration(labelText: 'راننده/اپراتور')),
        const SizedBox(height: 10),
        TextField(
            controller: note,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'توضیحات')),
        const SizedBox(height: 8),
        VipCard(
            child: Text(
                'هزینه شناسایی‌شده این کارکرد: ${tomanLabel(preview)}\nبه‌صورت خودکار هزینه «اجاره تجهیزات» پروژه ثبت می‌شود.',
                style: const TextStyle(fontSize: 12, height: 1.7))),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: saving
                ? null
                : () => runSave(() async {
                      final hoursValue = parseQuantityMilli(hours.text);
                      if (hoursValue == null || assetId == null ||
                          contractId == null) {
                        throw ArgumentError('مقدار، تجهیز و قرارداد را کامل کنید.');
                      }
                      final fuelValue = fuel.text.trim().isEmpty
                          ? 0
                          : tomanToRial(fuel.text, allowZero: true);
                      if (fuelValue == null) {
                        throw ArgumentError('هزینه سوخت معتبر نیست.');
                      }
                      await widget.store.recordFleetUsage(
                          widget.companyId, assetId!, contractId!,
                          date: date,
                          hoursMilli: hoursValue,
                          fuelCostRial: fuelValue,
                          operator: operator.text,
                          note: note.text);
                    }),
            child: Text(saving ? 'در حال ذخیره...' : 'ثبت کارکرد و هزینه')),
      ]),
    );
  }
}

class _FxRateSheet extends StatefulWidget {
  const _FxRateSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_FxRateSheet> createState() => _FxRateSheetState();
}

class _FxRateSheetState extends State<_FxRateSheet> with _SaveMixin {
  final rate = TextEditingController();
  final source = TextEditingController();
  String currency = 'USD';
  late String date;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'ثبت نرخ ارز',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
              initialValue: currency,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'ارز'),
              items: const [
                DropdownMenuItem(value: 'USD', child: Text('دلار آمریکا')),
                DropdownMenuItem(value: 'EUR', child: Text('یورو')),
                DropdownMenuItem(value: 'AED', child: Text('درهم امارات')),
                DropdownMenuItem(value: 'TRY', child: Text('لیر ترکیه')),
              ],
              onChanged: (value) => setState(() => currency = value ?? 'USD')),
          const SizedBox(height: 10),
          JalaliDateField(
              label: 'تاریخ نرخ',
              value: date,
              onChanged: (value) {
                if (value != null) setState(() => date = value);
              }),
          const SizedBox(height: 10),
          TextField(
              controller: rate,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'نرخ هر واحد به ریال *')),
          const SizedBox(height: 10),
          TextField(
              controller: source,
              decoration: const InputDecoration(
                  labelText: 'منبع نرخ (بانک، سامانه، بخشنامه)')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        final value = int.tryParse(
                            normalizeDigits(rate.text)
                                .replaceAll(RegExp(r'[,٬،\s]'), ''));
                        if (value == null || value <= 0) {
                          throw ArgumentError('نرخ ارز معتبر نیست.');
                        }
                        await widget.store.addFxRate(widget.companyId,
                            currencyCode: currency,
                            date: date,
                            rateRial: value,
                            source: source.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت نرخ')),
        ]),
      );
}

class _FxContractSheet extends StatefulWidget {
  const _FxContractSheet(
      {required this.store,
      required this.companyId,
      required this.contracts,
      required this.rates});
  final OfflineStore store;
  final int companyId;
  final List<Map<String, Object?>> contracts, rates;
  @override
  State<_FxContractSheet> createState() => _FxContractSheetState();
}

class _FxContractSheetState extends State<_FxContractSheet> with _SaveMixin {
  final amount = TextEditingController();
  final bookingRate = TextEditingController();
  final source = TextEditingController();
  int? contractId;
  String currency = 'USD';
  late String date;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
    contractId = widget.contracts.isEmpty
        ? null
        : widget.contracts.first['id'] as int;
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'قرارداد ارزی',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<int>(
              initialValue: contractId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'قرارداد'),
              items: [
                for (final row in widget.contracts)
                  DropdownMenuItem(
                      value: row['id'] as int,
                      child: Text(row['title'].toString(),
                          overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (value) => setState(() => contractId = value)),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
              initialValue: currency,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'ارز قرارداد'),
              items: const [
                DropdownMenuItem(value: 'USD', child: Text('دلار آمریکا')),
                DropdownMenuItem(value: 'EUR', child: Text('یورو')),
                DropdownMenuItem(value: 'AED', child: Text('درهم امارات')),
                DropdownMenuItem(value: 'TRY', child: Text('لیر ترکیه')),
              ],
              onChanged: (value) => setState(() => currency = value ?? 'USD')),
          const SizedBox(height: 10),
          TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'مبلغ ارزی (واحد کامل، مثلاً 125000) *')),
          const SizedBox(height: 10),
          TextField(
              controller: bookingRate,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'نرخ ثبت هنگام عقد (ریال) *')),
          const SizedBox(height: 10),
          JalaliDateField(
              label: 'تاریخ ثبت',
              value: date,
              onChanged: (value) {
                if (value != null) setState(() => date = value);
              }),
          const SizedBox(height: 10),
          TextField(
              controller: source,
              decoration:
                  const InputDecoration(labelText: 'منبع نرخ (اختیاری)')),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: saving
                  ? null
                  : () => runSave(() async {
                        if (contractId == null) {
                          throw ArgumentError('قرارداد را انتخاب کنید.');
                        }
                        final amountValue = int.tryParse(
                            normalizeDigits(amount.text)
                                .replaceAll(RegExp(r'[,٬،\s]'), ''));
                        final rateValue = int.tryParse(
                            normalizeDigits(bookingRate.text)
                                .replaceAll(RegExp(r'[,٬،\s]'), ''));
                        if (amountValue == null ||
                            amountValue <= 0 ||
                            rateValue == null ||
                            rateValue <= 0) {
                          throw ArgumentError('مبلغ یا نرخ ثبت معتبر نیست.');
                        }
                        await widget.store.setContractCurrency(
                            widget.companyId, contractId!,
                            currencyCode: currency,
                            foreignAmountMinor: amountValue * 100,
                            bookingRateRial: rateValue,
                            bookingDate: date,
                            source: source.text);
                      }),
              child: Text(saving ? 'در حال ذخیره...' : 'ثبت قرارداد ارزی')),
        ]),
      );
}

class _ApprovalSheet extends StatefulWidget {
  const _ApprovalSheet(
      {required this.store,
      required this.companyId,
      required this.statements});
  final OfflineStore store;
  final int companyId;
  final List<Map<String, Object?>> statements;
  @override
  State<_ApprovalSheet> createState() => _ApprovalSheetState();
}

class _ApprovalSheetState extends State<_ApprovalSheet> with _SaveMixin {
  final first = TextEditingController();
  final second = TextEditingController();
  int? statementId;

  @override
  void initState() {
    super.initState();
    statementId = widget.statements.first['id'] as int;
  }

  @override
  Widget build(BuildContext context) {
    final statement = widget.statements
        .firstWhere((row) => row['id'] == statementId);
    return _SheetShell(
      title: 'گردش تأیید صورت‌وضعیت',
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<int>(
            initialValue: statementId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'صورت‌وضعیت'),
            items: [
              for (final row in widget.statements)
                DropdownMenuItem(
                    value: row['id'] as int,
                    child: Text(
                        '${row['statement_no']} — ${row['contract_title']}',
                        overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => statementId = value)),
        const SizedBox(height: 10),
        TextField(
            controller: first,
            decoration:
                const InputDecoration(labelText: 'تأییدکننده مرحله ۱ *')),
        const SizedBox(height: 10),
        TextField(
            controller: second,
            decoration:
                const InputDecoration(labelText: 'تأییدکننده مرحله ۲ *')),
        const SizedBox(height: 8),
        const Text(
            'با تأیید مرحله دوم، وضعیت صورت‌وضعیت APPROVED می‌شود و مبالغ آن توسط SQLite قفل می‌شود.',
            style: TextStyle(color: muted, fontSize: 12, height: 1.6)),
        const SizedBox(height: 16),
        FilledButton(
            onPressed: saving
                ? null
                : () => runSave(() => widget.store.createApprovalRequest(
                      widget.companyId,
                      contractId: statement['contract_id'] as int,
                      entityType: 'statement',
                      entityId: statementId!,
                      title:
                          'تأیید صورت‌وضعیت ${statement['statement_no']}',
                      steps: [
                        ApprovalStepDraft(approverName: first.text),
                        ApprovalStepDraft(approverName: second.text),
                      ],
                    )),
            child: Text(saving ? 'در حال ذخیره...' : 'ایجاد گردش تأیید')),
      ]),
    );
  }
}
