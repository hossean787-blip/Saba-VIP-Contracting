import 'package:flutter/material.dart';

import '../core/brand.dart';
import '../core/theme.dart';
import '../data/offline_store.dart';
import '../data/portal_field_store.dart';
import '../widgets/ui.dart';

class PortalFieldScreen extends StatefulWidget {
  const PortalFieldScreen({
    super.key,
    required this.store,
    required this.company,
    required this.contractId,
  });

  final OfflineStore store;
  final Map<String, Object?> company;
  final int contractId;

  @override
  State<PortalFieldScreen> createState() => _PortalFieldScreenState();
}

class _PortalFieldScreenState extends State<PortalFieldScreen> {
  late Future<List<Map<String, Object?>>> portalFuture;
  late Future<List<Map<String, Object?>>> fieldFuture;

  int get companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    portalFuture = widget.store.portalUsers(companyId: companyId);
    fieldFuture = widget.store.fieldReports(companyId, widget.contractId);
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    try {
      await action();
      if (mounted) {
        setState(_load);
        showFeedback(context, success);
      }
    } catch (error) {
      if (mounted)
        showFeedback(context, 'عملیات انجام نشد: $error', error: true);
    }
  }

  Future<void> _newPortalUser() async {
    final username = TextEditingController();
    final password = TextEditingController();
    final displayName = TextEditingController();
    String role = 'CLIENT';
    String permission = 'VIEW';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('کاربر پرتال جدید'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: username,
                  decoration: const InputDecoration(labelText: 'نام کاربری')),
              TextField(
                  controller: password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'رمز عبور')),
              TextField(
                  controller: displayName,
                  decoration: const InputDecoration(labelText: 'نام نمایشی')),
              DropdownButtonFormField<String>(
                value: role,
                items: const [
                  DropdownMenuItem(value: 'CLIENT', child: Text('کارفرما')),
                  DropdownMenuItem(
                      value: 'SUBCONTRACTOR', child: Text('پیمانکار جزء')),
                ],
                onChanged: (value) =>
                    setDialogState(() => role = value ?? role),
                decoration: const InputDecoration(labelText: 'نقش'),
              ),
              DropdownButtonFormField<String>(
                value: permission,
                items: const [
                  DropdownMenuItem(value: 'VIEW', child: Text('مشاهده')),
                  DropdownMenuItem(value: 'REQUEST', child: Text('درخواست')),
                  DropdownMenuItem(value: 'UPLOAD', child: Text('بارگذاری')),
                ],
                onChanged: (value) =>
                    setDialogState(() => permission = value ?? permission),
                decoration:
                    const InputDecoration(labelText: 'دسترسی قرارداد فعال'),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('انصراف')),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ثبت'),
            ),
          ],
        ),
      ),
    );
    if (saved != true) return;
    await _run(() async {
      final userId = await widget.store.createPortalUser(
        companyId: companyId,
        username: username.text,
        password: password.text,
        displayName: displayName.text,
        role: role,
      );
      await widget.store.grantPortalContract(userId, widget.contractId,
          permission: permission);
    }, 'کاربر پرتال ثبت شد.');
  }

  Future<void> _newFieldReport() async {
    final date = TextEditingController(
        text: DateTime.now().toIso8601String().substring(0, 10));
    final notes = TextEditingController();
    final progress = TextEditingController(text: '0');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('گزارش کارگاهی'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: date,
              decoration:
                  const InputDecoration(labelText: 'تاریخ (YYYY-MM-DD)')),
          TextField(
              controller: progress,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'پیشرفت %')),
          TextField(
              controller: notes,
              decoration: const InputDecoration(labelText: 'توضیحات')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ثبت')),
        ],
      ),
    );
    if (saved != true) return;
    await _run(() async {
      await widget.store.recordFieldReport(
        companyId,
        widget.contractId,
        reportDate: date.text,
        progressPercent: int.tryParse(progress.text) ?? 0,
        notes: notes.text,
        createdBy: 'کاربر میدانی',
      );
    }, 'گزارش کارگاهی ثبت شد.');
  }

  Future<void> _newMaterialRequest() async {
    final item = TextEditingController();
    final quantity = TextEditingController(text: '0');
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('درخواست مصالح'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: item,
              decoration: const InputDecoration(labelText: 'نام مصالح')),
          TextField(
              controller: quantity,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'مقدار (میلی واحد)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('انصراف')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('ثبت')),
        ],
      ),
    );
    if (saved != true) return;
    await _run(() async {
      await widget.store.requestFieldMaterial(
        companyId,
        widget.contractId,
        itemName: item.text,
        quantityMilli: int.tryParse(quantity.text) ?? 0,
        requestedBy: 'کاربر میدانی',
      );
    }, 'درخواست مصالح ثبت شد.');
  }

  Future<void> _sync() async {
    await _run(() async {
      final count = (await widget.store.pendingFieldSync(companyId)).length;
      if (mounted) {
        showFeedback(
            context,
            '$count مورد در صف همگام‌سازی است. تا تأیید سرور هیچ موردی همگام‌شده '
            'علامت نمی‌خورد؛ ارسال از بخش همگام‌سازی (سرور و توکن) انجام می‌شود.');
      }
    }, 'وضعیت صف همگام‌سازی بررسی شد.');
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text(productNameFa),
          bottom: const TabBar(tabs: [
            Tab(text: 'پرتال'),
            Tab(text: 'کارگاه'),
          ]),
        ),
        body: TabBarView(children: [
          _portalTab(),
          _fieldTab(),
        ]),
      ),
    );
  }

  Widget _portalTab() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: portalFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            FilledButton.icon(
              onPressed: _newPortalUser,
              icon: const Icon(Icons.person_add_alt_1_outlined),
              label: const Text('کاربر پرتال جدید'),
            ),
            const SizedBox(height: 12),
            if (snapshot.data!.isEmpty)
              const EmptyView(
                  title: 'کاربری ثبت نشده',
                  subtitle: 'برای کارفرما یا پیمانکار جزء حساب پرتال بسازید.',
                  icon: Icons.lock_person_outlined)
            else
              for (final user in snapshot.data!)
                VipCard(
                  child: Text(
                      '${user['display_name']} • ${user['username']} • ${user['role']}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
          ],
        );
      },
    );
  }

  Widget _fieldTab() {
    return FutureBuilder<List<Map<String, Object?>>>(
      future: fieldFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                  onPressed: _newFieldReport,
                  icon: const Icon(Icons.note_add_outlined),
                  label: const Text('گزارش کارگاهی')),
              OutlinedButton.icon(
                  onPressed: _newMaterialRequest,
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('درخواست مصالح')),
              OutlinedButton.icon(
                  onPressed: _sync,
                  icon: const Icon(Icons.sync_outlined),
                  label: const Text('همگام‌سازی')),
            ]),
            const SizedBox(height: 12),
            if (snapshot.data!.isEmpty)
              const EmptyView(
                  title: 'گزارشی ثبت نشده',
                  subtitle: 'گزارش روزانه کارگاه را ثبت کنید.',
                  icon: Icons.construction_outlined)
            else
              for (final report in snapshot.data!)
                VipCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            'گزارش ${report['report_date']} • پیشرفت ${report['progress_percent']}٪',
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        if ((report['notes'] ?? '').toString().isNotEmpty)
                          Text(report['notes'].toString(),
                              style:
                                  const TextStyle(color: muted, fontSize: 12)),
                        Text('وضعیت همگام‌سازی: ${report['sync_status']}',
                            style: const TextStyle(color: muted, fontSize: 11)),
                      ]),
                ),
          ],
        );
      },
    );
  }
}
