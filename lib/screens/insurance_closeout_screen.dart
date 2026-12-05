import 'package:flutter/material.dart';

import '../core/format.dart';
import '../data/contracting_v15_store.dart';
import '../data/offline_store.dart';
import '../widgets/ui.dart';

class InsuranceCloseoutScreen extends StatefulWidget {
  const InsuranceCloseoutScreen({
    super.key,
    required this.store,
    required this.company,
    required this.contractId,
  });

  final OfflineStore store;
  final Map<String, Object?> company;
  final int contractId;

  @override
  State<InsuranceCloseoutScreen> createState() =>
      _InsuranceCloseoutScreenState();
}

class _InsuranceCloseoutScreenState extends State<InsuranceCloseoutScreen> {
  int get companyId => widget.company['id'] as int;
  Map<String, Object?>? profile;
  List<Map<String, Object?>> rates = const [];
  List<Map<String, Object?>> requests = const [];
  List<Map<String, Object?>> certificates = const [];
  List<Map<String, Object?>> stages = const [];
  List<Map<String, Object?>> statements = const [];
  List<Map<String, Object?>> retentions = const [];
  List<Map<String, Object?>> employees = const [];
  List<Map<String, Object?>> payroll = const [];
  List<Map<String, Object?>> hse = const [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final values = await Future.wait([
      widget.store.insuranceProfile(companyId, widget.contractId),
      widget.store.insuranceRates(companyId),
      widget.store.clearanceRequests(companyId, widget.contractId),
      widget.store.insuranceCertificates(companyId, widget.contractId),
      widget.store.closeoutStages(companyId, widget.contractId),
      widget.store.finalStatements(companyId, widget.contractId),
      widget.store.retentions(companyId, widget.contractId),
      widget.store.employees(companyId),
      widget.store.payrollRuns(companyId),
      widget.store.hseIncidents(companyId, widget.contractId),
    ]);
    if (!mounted) return;
    setState(() {
      profile = values[0] as Map<String, Object?>?;
      rates = values[1] as List<Map<String, Object?>>;
      requests = values[2] as List<Map<String, Object?>>;
      certificates = values[3] as List<Map<String, Object?>>;
      stages = values[4] as List<Map<String, Object?>>;
      statements = values[5] as List<Map<String, Object?>>;
      retentions = values[6] as List<Map<String, Object?>>;
      employees = values[7] as List<Map<String, Object?>>;
      payroll = values[8] as List<Map<String, Object?>>;
      hse = values[9] as List<Map<String, Object?>>;
      loading = false;
    });
  }

  Future<Map<String, String>?> _form(
      String title, List<(String, String, String)> fields) async {
    final controllers = {
      for (final field in fields) field.$1: TextEditingController()
    };
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[field.$1],
                    keyboardType: field.$3 == 'int'
                        ? TextInputType.number
                        : TextInputType.text,
                    decoration: InputDecoration(labelText: field.$2),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(context, {
                    for (final field in fields)
                      field.$1: controllers[field.$1]!.text.trim()
                  }),
              child: const Text('ثبت')),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    return result;
  }

  Future<void> _saveProfile() async {
    final data = await _form('پرونده بیمه قرارداد', [
      ('case', 'شماره پرونده بیمه', 'text'),
      ('workshop', 'کد کارگاه', 'text'),
      ('branch', 'شعبه تأمین اجتماعی', 'text'),
      ('type', 'نوع قرارداد', 'text'),
      ('category', 'دسته اجرا', 'text'),
      ('responsible', 'مسئول پیگیری', 'text'),
      ('materials', 'مصالح کارفرما (ریال)', 'int'),
    ]);
    if (data == null) return;
    try {
      await widget.store.saveInsuranceProfile(
        companyId,
        widget.contractId,
        caseNo: data['case'],
        workshopCode: data['workshop'],
        branchName: data['branch'],
        contractType: data['type'],
        executionCategory: data['category'],
        responsibleName: data['responsible'],
        employerMaterialsRial: int.tryParse(data['materials'] ?? '') ?? 0,
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _addRate() async {
    final data = await _form('نرخ بیمه نسخه‌دار', [
      ('code', 'کد نرخ', 'text'),
      ('title', 'عنوان', 'text'),
      ('rate', 'نرخ (واحد پایه ۱۰۰۰۰)', 'int'),
      ('mode', 'مبنا: GROSS / GROSS_MINUS_MATERIALS / LABOR', 'text'),
      ('from', 'تاریخ اجرا (YYYY-MM-DD)', 'text'),
      ('to', 'تاریخ پایان اختیاری', 'text'),
      ('source', 'منبع قانونی', 'text'),
      ('version', 'نسخه', 'int'),
    ]);
    if (data == null) return;
    try {
      await widget.store.addInsuranceRate(
        companyId,
        code: data['code'] ?? '',
        title: data['title'] ?? '',
        rateBp: int.tryParse(data['rate'] ?? '') ?? -1,
        baseMode: data['mode'] ?? '',
        effectiveFrom: data['from'] ?? '',
        effectiveTo: (data['to'] ?? '').isEmpty ? null : data['to'],
        sourceRef: data['source'] ?? '',
        version: int.tryParse(data['version'] ?? '') ?? 1,
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _calculate() async {
    final data = await _form('محاسبه بیمه', [
      ('code', 'کد نرخ', 'text'),
      ('date', 'تاریخ محاسبه (YYYY-MM-DD)', 'text'),
      ('gross', 'کارکرد ناخالص (ریال)', 'int'),
      ('materials', 'مصالح (ریال)', 'int'),
      ('labor', 'دستمزد (ریال)', 'int'),
      ('adjust', 'تعدیل دستی (ریال)', 'int'),
    ]);
    if (data == null) return;
    try {
      final result = await widget.store.calculateInsurance(
        companyId,
        widget.contractId,
        rateCode: data['code'] ?? '',
        asOfDate: data['date'] ?? '',
        grossWorkRial: int.tryParse(data['gross'] ?? '') ?? 0,
        materialsRial: int.tryParse(data['materials'] ?? '') ?? 0,
        laborRial: int.tryParse(data['labor'] ?? '') ?? 0,
        manualAdjustmentRial: int.tryParse(data['adjust'] ?? '') ?? 0,
      );
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('ریز محاسبه بیمه'),
          content: Text(
            'نرخ: ${result.rateCode} (نسخه ${result.version})\n'
            'مبنا: ${result.baseMode}\n'
            'مبلغ مبنا: ${grouped(result.baseRial)} ریال\n'
            'نرخ: ${result.rateBp} واحد پایه\n'
            'محاسبه: ${grouped(result.calculatedRial)} ریال\n'
            'تعدیل: ${grouped(result.adjustmentRial)} ریال\n'
            'جمع: ${grouped(result.totalRial)} ریال\n'
            'منبع: ${result.sourceRef}\n'
            'اجرا از: ${result.effectiveFrom}',
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('بستن'))
          ],
        ),
      );
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _createClearance() async {
    final data = await _form('درخواست مفاصاحساب', [
      ('no', 'شماره درخواست', 'text'),
      ('date', 'تاریخ درخواست', 'text'),
      ('branch', 'شعبه', 'text'),
      ('responsible', 'مسئول پیگیری', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.createClearanceRequest(
        companyId,
        widget.contractId,
        requestNo: data['no'] ?? '',
        requestDate: data['date'] ?? '',
        branchName: data['branch'],
        responsibleName: data['responsible'],
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _advanceRequest(Map<String, Object?> request) async {
    final data = await _form('تغییر وضعیت درخواست', [
      ('status', 'وضعیت جدید', 'text'),
      ('date', 'تاریخ رویداد', 'text'),
      ('note', 'توضیح', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.transitionClearanceRequest(
        companyId,
        request['id'] as int,
        toStatus: data['status'] ?? '',
        eventDate: data['date'] ?? '',
        note: data['note'],
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _registerCertificate() async {
    final data = await _form('ثبت مفاصاحساب', [
      ('no', 'شماره مفاصاحساب', 'text'),
      ('date', 'تاریخ صدور', 'text'),
      ('base', 'مبلغ مبنا', 'int'),
      ('debt', 'بدهی اعلام‌شده', 'int'),
      ('paid', 'مبلغ پرداخت‌شده', 'int'),
      ('receipt', 'شماره رسید', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.registerInsuranceCertificate(
        companyId,
        widget.contractId,
        certificateNo: data['no'] ?? '',
        issueDate: data['date'] ?? '',
        baseRial: int.tryParse(data['base'] ?? '') ?? 0,
        debtRial: int.tryParse(data['debt'] ?? '') ?? 0,
        paidRial: int.tryParse(data['paid'] ?? '') ?? 0,
        receiptNo: data['receipt'],
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _saveStage() async {
    final data = await _form('مرحله تحویل', [
      ('stage', 'مرحله', 'text'),
      ('date', 'تاریخ', 'text'),
      ('status', 'وضعیت PENDING/IN_PROGRESS/DONE/REJECTED', 'text'),
      ('responsible', 'مسئول', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.saveCloseoutStage(
        companyId,
        widget.contractId,
        stage: data['stage'] ?? '',
        stageDate: (data['date'] ?? '').isEmpty ? null : data['date'],
        status: (data['status'] ?? '').isEmpty ? 'PENDING' : data['status']!,
        responsibleName: data['responsible'],
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _releaseRetention(Map<String, Object?> row) async {
    final data = await _form('آزادسازی سپرده', [
      ('amount', 'مبلغ آزادسازی', 'int'),
      ('date', 'تاریخ آزادسازی', 'text'),
      ('approver', 'تأییدکننده', 'text'),
      ('reason', 'دلیل', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.releaseRetention(
        companyId,
        row['id'] as int,
        releaseDate: data['date'] ?? '',
        amountRial: int.tryParse(data['amount'] ?? '') ?? 0,
        approvedBy: data['approver'],
        reason: data['reason'],
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _addEmployee() async {
    final data = await _form('کارمند جدید', [
      ('name', 'نام', 'text'),
      ('national', 'کد ملی', 'text'),
      ('job', 'عنوان شغلی', 'text'),
      ('salary', 'حقوق پایه', 'int'),
    ]);
    if (data == null) return;
    try {
      await widget.store.addEmployee(
        companyId,
        fullName: data['name'] ?? '',
        nationalId: data['national'],
        jobTitle: data['job'],
        baseSalaryRial: int.tryParse(data['salary'] ?? '') ?? 0,
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _addHse() async {
    final data = await _form('ثبت رویداد HSE', [
      ('date', 'تاریخ', 'text'),
      ('kind', 'نوع', 'text'),
      ('severity', 'شدت', 'text'),
      ('description', 'شرح', 'text'),
    ]);
    if (data == null) return;
    try {
      await widget.store.addHseIncident(
        companyId,
        widget.contractId,
        incidentDate: data['date'] ?? '',
        kind: data['kind'] ?? '',
        severity:
            (data['severity'] ?? '').isEmpty ? 'MEDIUM' : data['severity']!,
        description: data['description'] ?? '',
      );
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('بیمه، مفاصاحساب و تسویه'),
          bottom: const TabBar(isScrollable: true, tabs: [
            Tab(text: 'پرونده بیمه'),
            Tab(text: 'محاسبه و نرخ'),
            Tab(text: 'مفاصاحساب'),
            Tab(text: 'تسویه نهایی'),
            Tab(text: 'حقوق و HSE'),
          ]),
        ),
        body: TabBarView(children: [
          _profileTab(),
          _ratesTab(),
          _clearanceTab(),
          _closeoutTab(),
          _hrHseTab(),
        ]),
      ),
    );
  }

  Widget _profileTab() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeading('پرونده بیمه قرارداد',
              trailing: IconButton(
                  onPressed: _saveProfile, icon: const Icon(Icons.add))),
          const SizedBox(height: 8),
          if (profile == null)
            const EmptyView(
                title: 'پرونده بیمه ثبت نشده',
                subtitle: 'اطلاعات پرونده را ثبت کنید.',
                icon: Icons.health_and_safety_outlined)
          else
            VipCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('شماره پرونده: ${profile!['case_no'] ?? '—'}'),
                  Text('کد کارگاه: ${profile!['workshop_code'] ?? '—'}'),
                  Text('شعبه: ${profile!['branch_name'] ?? '—'}'),
                  Text('وضعیت: ${profile!['insurance_status']}'),
                  Text(
                      'مصالح کارفرما: ${grouped(profile!['employer_materials_rial'] as int? ?? 0)} ریال'),
                ],
              ),
            ),
        ],
      );

  Widget _ratesTab() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeading('نرخ‌های نسخه‌دار',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(onPressed: _addRate, icon: const Icon(Icons.add)),
                IconButton(
                    onPressed: _calculate,
                    icon: const Icon(Icons.calculate_outlined)),
              ])),
          const SizedBox(height: 8),
          if (rates.isEmpty)
            const EmptyView(
                title: 'نرخی ثبت نشده',
                subtitle:
                    'نرخ قانونی را با منبع و تاریخ اجرا ثبت کنید؛ محاسبه بدون نرخ معتبر انجام نمی‌شود.',
                icon: Icons.rule_outlined)
          else
            ...rates.map((row) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: VipCard(
                    child: ListTile(
                      title: Text('${row['title']} (${row['code']})'),
                      subtitle: Text(
                          '${row['rate_bp']} واحد پایه — ${row['base_mode']} — از ${row['effective_from']}'),
                      trailing: Text('v${row['version']}'),
                    ),
                  ),
                )),
        ],
      );

  Widget _clearanceTab() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeading('درخواست مفاصاحساب',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    onPressed: _createClearance, icon: const Icon(Icons.add)),
                IconButton(
                    onPressed: _registerCertificate,
                    icon: const Icon(Icons.verified_outlined)),
              ])),
          const SizedBox(height: 8),
          if (requests.isEmpty)
            const EmptyView(
                title: 'درخواستی ثبت نشده',
                subtitle: 'گردش کار مفاصاحساب را شروع کنید.',
                icon: Icons.description_outlined)
          else
            ...requests.map((row) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: VipCard(
                    child: ListTile(
                      title: Text('${row['request_no']} — ${row['status']}'),
                      subtitle: Text(
                          'تاریخ: ${row['request_date']} — بدهی: ${grouped(row['assessed_rial'] as int? ?? 0)}'),
                      trailing: IconButton(
                          onPressed: () => _advanceRequest(row),
                          icon: const Icon(Icons.arrow_forward)),
                    ),
                  ),
                )),
          const SizedBox(height: 12),
          if (certificates.isNotEmpty)
            ...certificates.map((row) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: VipCard(
                    child: ListTile(
                      title: Text('مفاصاحساب ${row['certificate_no']}'),
                      subtitle: Text(
                          'صدور: ${row['issue_date']} — وضعیت: ${row['verification_status']}'),
                    ),
                  ),
                )),
        ],
      );

  Widget _closeoutTab() {
    final report =
        widget.store.finalSettlementReport(companyId, widget.contractId);
    return FutureBuilder<FinalSettlementReport>(
      future: report,
      builder: (context, snapshot) {
        final value = snapshot.data;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SectionHeading('مراحل تحویل و تسویه',
                trailing: IconButton(
                    onPressed: _saveStage, icon: const Icon(Icons.add))),
            const SizedBox(height: 8),
            ...stages.map((row) => VipCard(
                  child: ListTile(
                    title: Text('${row['stage']} — ${row['status']}'),
                    subtitle: Text('${row['stage_date'] ?? '—'}'),
                  ),
                )),
            const SizedBox(height: 16),
            SectionHeading('صورت‌وضعیت قطعی'),
            ...statements.map((row) => VipCard(
                  child: ListTile(
                    title: Text('${row['statement_no']} — ${row['status']}'),
                    subtitle: Text(
                        'خالص: ${grouped(row['net_payable_rial'] as int? ?? 0)} ریال'),
                  ),
                )),
            const SizedBox(height: 16),
            SectionHeading('سپرده‌ها'),
            ...retentions.map((row) => VipCard(
                  child: ListTile(
                    title: Text('${row['title']} (${row['kind']})'),
                    subtitle: Text(
                        'مانده: ${grouped((row['retained_rial'] as int) - (row['released_rial'] as int))} — ${row['status']}'),
                    trailing: IconButton(
                        onPressed: () => _releaseRetention(row),
                        icon: const Icon(Icons.lock_open_outlined)),
                  ),
                )),
            const SizedBox(height: 16),
            SectionHeading('گزارش تسویه'),
            if (value == null)
              const Center(child: CircularProgressIndicator())
            else
              VipCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('مبلغ قرارداد: ${grouped(value.contractAmountRial)}'),
                    Text('الحاقیه‌ها: ${grouped(value.variationsRial)}'),
                    Text('صورت‌وضعیت‌ها: ${grouped(value.statementsRial)}'),
                    Text('هزینه‌ها: ${grouped(value.expensesRial)}'),
                    Text('پرداخت‌ها: ${grouped(value.paymentsRial)}'),
                    Text('دریافت‌ها: ${grouped(value.receiptsRial)}'),
                    Text(
                        'سپرده نگه‌داشته: ${grouped(value.retentionsHeldRial)}'),
                    Text(
                        'بیمه اعلام‌شده: ${grouped(value.insuranceAssessedRial)}'),
                    Text(
                        'بیمه پرداخت‌شده: ${grouped(value.insurancePaidRial)}'),
                    Text(
                        'هزینه پرداخت‌نشده: ${grouped(value.unpaidExpensesRial)}'),
                    Text('مانده: ${grouped(value.balanceRial)}'),
                    Text('وضعیت مفاصاحساب: ${value.clearanceStatus}'),
                    Text(value.canClose
                        ? 'قابل بستن است.'
                        : 'تعهدات باز وجود دارد؛ بستن مجاز نیست.'),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _hrHseTab() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SectionHeading('کارکنان',
              trailing: IconButton(
                  onPressed: _addEmployee, icon: const Icon(Icons.add))),
          ...employees.map((row) => VipCard(
                child: ListTile(
                  title: Text('${row['full_name']}'),
                  subtitle: Text(
                      '${row['job_title'] ?? '—'} — حقوق پایه: ${grouped(row['base_salary_rial'] as int? ?? 0)}'),
                ),
              )),
          const SizedBox(height: 16),
          SectionHeading('لیست‌های حقوق'),
          ...payroll.map((row) => VipCard(
                child: ListTile(
                  title: Text('${row['period']} — ${row['status']}'),
                  subtitle: Text(
                      'خالص: ${grouped(row['total_net_rial'] as int? ?? 0)}'),
                ),
              )),
          const SizedBox(height: 16),
          SectionHeading('HSE',
              trailing:
                  IconButton(onPressed: _addHse, icon: const Icon(Icons.add))),
          ...hse.map((row) => VipCard(
                child: ListTile(
                  title: Text('${row['kind']} — ${row['severity']}'),
                  subtitle:
                      Text('${row['incident_date']} — ${row['description']}'),
                ),
              )),
        ],
      );
}
