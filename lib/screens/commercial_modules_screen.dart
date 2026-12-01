import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../modules/commercial_modules.dart';
import '../widgets/ui.dart';

class CommercialModulesScreen extends StatefulWidget {
  const CommercialModulesScreen({super.key});

  @override
  State<CommercialModulesScreen> createState() =>
      _CommercialModulesScreenState();
}

class _CommercialModulesScreenState extends State<CommercialModulesScreen> {
  final _store = CommercialModuleStore();
  List<SalesInvoice> _invoices = <SalesInvoice>[];
  List<PayrollRecord> _payroll = <PayrollRecord>[];
  List<FixedAsset> _assets = <FixedAsset>[];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final invoices = await _store.loadInvoices();
    final payroll = await _store.loadPayroll();
    final assets = await _store.loadAssets();
    if (!mounted) return;
    setState(() {
      _invoices = invoices;
      _payroll = payroll;
      _assets = assets;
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

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('فروش، حقوق و دارایی'),
          bottom: const TabBar(tabs: [
            Tab(text: 'فاکتور فروش'),
            Tab(text: 'حقوق'),
            Tab(text: 'دارایی ثابت'),
          ]),
        ),
        body: TabBarView(children: [
          _invoiceTab(),
          _payrollTab(),
          _assetTab(),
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
