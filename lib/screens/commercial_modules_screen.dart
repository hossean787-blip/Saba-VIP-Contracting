import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../data/offline_store.dart';
import '../modules/commercial_modules.dart';
import '../modules/hse_store.dart';
import '../widgets/ui.dart';

class CommercialModulesScreen extends StatefulWidget {
  const CommercialModulesScreen({super.key, required this.store});
  final OfflineStore store;

  @override
  State<CommercialModulesScreen> createState() =>
      _CommercialModulesScreenState();
}

class _CommercialModulesScreenState extends State<CommercialModulesScreen> {
  late final _store = CommercialModuleStore(widget.store.db);
  late final _hseStore = HseStore(widget.store.db);
  List<SalesInvoice> _invoices = <SalesInvoice>[];
  List<PayrollRecord> _payroll = <PayrollRecord>[];
  List<FixedAsset> _assets = <FixedAsset>[];
  List<HseIncident> _incidents = <HseIncident>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final invoices = await _store.loadInvoices();
    final payroll = await _store.loadPayroll();
    final assets = await _store.loadAssets();
    final incidents = await _hseStore.load();
    if (!mounted) return;
    setState(() {
      _invoices = invoices;
      _payroll = payroll;
      _assets = assets;
      _incidents = incidents;
    });
  }

  Future<void> _addInvoice() async {
    final customer = await _askText('مشتری', 'نام مشتری');
    if (customer == null || customer.trim().isEmpty) return;
    final amount = await _askAmount('مبلغ فاکتور (ریال)');
    if (amount == null) return;
    final next = _invoices.isEmpty ? 1 : _invoices.last.id + 1;
    final item = SalesInvoice(
      id: next,
      customer: customer.trim(),
      amountRial: amount,
      date: DateTime.now().toIso8601String().substring(0, 10),
    );
    await _store.saveInvoices(<SalesInvoice>[..._invoices, item]);
    await _load();
  }

  Future<void> _addPayroll() async {
    final employee = await _askText('کارمند', 'نام کارمند');
    if (employee == null || employee.trim().isEmpty) return;
    final amount = await _askAmount('حقوق ماهانه (ریال)');
    if (amount == null) return;
    final next = _payroll.isEmpty ? 1 : _payroll.last.id + 1;
    final item = PayrollRecord(
      id: next,
      employee: employee.trim(),
      amountRial: amount,
      month: DateTime.now().toIso8601String().substring(0, 7),
    );
    await _store.savePayroll(<PayrollRecord>[..._payroll, item]);
    await _load();
  }

  Future<void> _addAsset() async {
    final name = await _askText('دارایی', 'نام دارایی');
    if (name == null || name.trim().isEmpty) return;
    final cost = await _askAmount('بهای تمام‌شده (ریال)');
    if (cost == null) return;
    final next = _assets.isEmpty ? 1 : _assets.last.id + 1;
    final item = FixedAsset(
      id: next,
      name: name.trim(),
      costRial: cost,
      acquiredDate: DateTime.now().toIso8601String().substring(0, 10),
    );
    await _store.saveAssets(<FixedAsset>[..._assets, item]);
    await _load();
  }

  Future<void> _addIncident() async {
    final desc = await _askText('شرح حادثه', 'شرح');
    if (desc == null || desc.trim().isEmpty) return;
    final next = _incidents.isEmpty ? 1 : _incidents.last.id + 1;
    final item = HseIncident(
      id: next,
      date: DateTime.now().toIso8601String().substring(0, 10),
      type: 'INCIDENT',
      severity: 'MEDIUM',
      description: desc.trim(),
    );
    await _hseStore.add(item);
    await _load();
  }

  Future<String?> _askText(String title, String hint) {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('ثبت')),
        ],
      ),
    );
  }

  Future<int?> _askAmount(String label) async {
    final text = await _askText(label, 'مثلاً 1250000');
    if (text == null) return null;
    return int.tryParse(text.replaceAll(',', '').trim());
  }

  Widget _hseTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeading('حوادث و ایمنی (HSE)',
            trailing: IconButton(
                onPressed: _addIncident, icon: const Icon(Icons.add))),
        const SizedBox(height: 8),
        if (_incidents.isEmpty)
          const EmptyView(
              title: 'حادثه‌ای ثبت نشده',
              subtitle: 'اولین گزارش HSE را ثبت کنید.',
              icon: Icons.health_and_safety_outlined)
        else
          ..._incidents.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VipCard(
                  child: ListTile(
                    title: Text(item.description),
                    subtitle: Text('${item.date} — ${item.severity}'),
                  ),
                ),
              )),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('فروش، حقوق و دارایی'),
          bottom: const TabBar(tabs: [
            Tab(text: 'فاکتور فروش'),
            Tab(text: 'حقوق'),
            Tab(text: 'دارایی ثابت'),
            Tab(text: 'HSE'),
          ]),
        ),
        body: TabBarView(children: [
          _invoiceTab(),
          _payrollTab(),
          _assetTab(),
          _hseTab(),
        ]),
      ),
    );
  }

  Widget _invoiceTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeading('فاکتورهای فروش',
            trailing: IconButton(
                onPressed: _addInvoice, icon: const Icon(Icons.add))),
        const SizedBox(height: 8),
        if (_invoices.isEmpty)
          const EmptyView(
              title: 'فاکتوری ثبت نشده',
              subtitle: 'اولین فاکتور فروش را ثبت کنید.',
              icon: Icons.receipt_long_outlined)
        else
          ..._invoices.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VipCard(
                  child: ListTile(
                    title: Text(item.customer),
                    subtitle: Text(item.date),
                    trailing: Text(grouped(item.amountRial),
                        style: const TextStyle(color: champagne)),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _payrollTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeading('حقوق و دستمزد',
            trailing: IconButton(
                onPressed: _addPayroll, icon: const Icon(Icons.add))),
        const SizedBox(height: 8),
        if (_payroll.isEmpty)
          const EmptyView(
              title: 'حقوقی ثبت نشده',
              subtitle: 'اولین رکورد حقوق را ثبت کنید.',
              icon: Icons.badge_outlined)
        else
          ..._payroll.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VipCard(
                  child: ListTile(
                    title: Text(item.employee),
                    subtitle: Text(item.month),
                    trailing: Text(grouped(item.amountRial),
                        style: const TextStyle(color: champagne)),
                  ),
                ),
              )),
      ],
    );
  }

  Widget _assetTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeading('دارایی‌های ثابت',
            trailing:
                IconButton(onPressed: _addAsset, icon: const Icon(Icons.add))),
        const SizedBox(height: 8),
        if (_assets.isEmpty)
          const EmptyView(
              title: 'دارایی ثبت نشده',
              subtitle: 'اولین دارایی ثابت را ثبت کنید.',
              icon: Icons.apartment_outlined)
        else
          ..._assets.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: VipCard(
                  child: ListTile(
                    title: Text(item.name),
                    subtitle: Text(item.acquiredDate),
                    trailing: Text(grouped(item.costRial),
                        style: const TextStyle(color: champagne)),
                  ),
                ),
              )),
      ],
    );
  }
}
