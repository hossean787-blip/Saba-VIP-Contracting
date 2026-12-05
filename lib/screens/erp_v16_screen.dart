import 'package:flutter/material.dart';

import '../core/format.dart';
import '../data/accounting_store.dart';
import '../data/erp_v16_store.dart';
import '../data/gl_posting.dart';
import '../data/offline_store.dart';
import '../data/sync_engine.dart';
import '../security/rbac.dart';
import '../widgets/ui.dart';

class ErpV16Screen extends StatefulWidget {
  const ErpV16Screen({
    super.key,
    required this.store,
    required this.company,
    required this.contractId,
  });

  final OfflineStore store;
  final Map<String, Object?> company;
  final int contractId;

  @override
  State<ErpV16Screen> createState() => _ErpV16ScreenState();
}

class _ErpV16ScreenState extends State<ErpV16Screen> {
  int get companyId => widget.company['id'] as int;
  bool loading = true;
  List<Map<String, Object?>> customers = const [];
  List<Map<String, Object?>> invoices = const [];
  List<Map<String, Object?>> assets = const [];
  List<Map<String, Object?>> letters = const [];
  List<Map<String, Object?>> periods = const [];
  List<Map<String, Object?>> users = const [];
  List<Map<String, Object?>> outbox = const [];
  List<Map<String, Object?>> conflicts = const [];
  SalesTotals? sales;
  GlReconciliationReport? reconciliation;
  final serverController = TextEditingController();
  final tokenController = TextEditingController();
  bool syncing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    serverController.dispose();
    tokenController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final values = await Future.wait([
      widget.store.customers(companyId),
      widget.store.db.query('sales_invoices',
          where: 'company_id=?', whereArgs: [companyId], orderBy: 'id DESC'),
      widget.store.fixedAssets(companyId),
      widget.store.letters(companyId),
      widget.store.fiscalPeriods(companyId),
      widget.store.companyUsers(companyId),
    ]);
    final totals = await widget.store.salesTotals(companyId);
    final report = await widget.store.reconcileLedger(companyId);
    final sync = SyncEngine(
      widget.store,
      baseUri: Uri.parse(serverController.text.trim().isEmpty
          ? 'http://127.0.0.1'
          : serverController.text.trim()),
      token: tokenController.text.trim(),
      companyId: companyId,
      deviceId: 'ui-device',
    );
    final queued = await sync.outbox();
    final open = await sync.openConflicts();
    sync.close();
    if (!mounted) return;
    setState(() {
      customers = values[0];
      invoices = values[1];
      assets = values[2];
      letters = values[3];
      periods = values[4];
      users = values[5];
      sales = totals;
      reconciliation = report;
      outbox = queued;
      conflicts = open;
      loading = false;
    });
  }

  Future<Map<String, String>?> _form(
      String title, List<(String, String)> fields) async {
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

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (error) {
      if (mounted) showFeedback(context, '$error', error: true);
    }
  }

  Future<void> _syncNow() async {
    final server = serverController.text.trim();
    final token = tokenController.text.trim();
    if (server.isEmpty || token.isEmpty) {
      showFeedback(context, 'آدرس سرور و توکن را وارد کنید.', error: true);
      return;
    }
    setState(() => syncing = true);
    final engine = SyncEngine(
      widget.store,
      baseUri: Uri.parse(server),
      token: token,
      companyId: companyId,
      deviceId: 'ui-device',
    );
    try {
      final result = await engine.sync();
      await _load();
      if (mounted) {
        showFeedback(
            context,
            'ارسال ${result.pushed}، دریافت ${result.pulled}، '
            'تعارض ${result.conflicts}');
      }
    } catch (error) {
      if (mounted)
        showFeedback(context, 'همگام‌سازی ناموفق: $error', error: true);
    } finally {
      engine.close();
      if (mounted) setState(() => syncing = false);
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
          title: const Text('فروش، دارایی، مکاتبات و دوره مالی'),
          bottom: const TabBar(tabs: [
            Tab(text: 'فروش'),
            Tab(text: 'دارایی ثابت'),
            Tab(text: 'مکاتبات'),
            Tab(text: 'دوره مالی'),
            Tab(text: 'همگام‌سازی'),
          ]),
        ),
        body: TabBarView(children: [
          _salesTab(),
          _assetsTab(),
          _lettersTab(),
          _periodsTab(),
          _syncTab(),
        ]),
      ),
    );
  }

  Widget _salesTab() {
    final totals = sales;
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (totals != null)
        VipCard(
          child: Wrap(spacing: 18, runSpacing: 6, children: [
            Text('فاکتور تأییدشده: ${totals.invoiceCount}'),
            Text('فروش: ${tomanLabel(totals.totalRial)}'),
            Text('دریافت: ${tomanLabel(totals.receivedRial)}'),
            Text('مانده: ${tomanLabel(totals.outstandingRial)}'),
          ]),
        ),
      Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () async {
                  final data = await _form('مشتری جدید', [
                    ('name', 'نام مشتری'),
                    ('phone', 'تلفن'),
                  ]);
                  if (data == null) return;
                  await _run(() async {
                    await widget.store.addCustomer(companyId,
                        name: data['name'] ?? '', phone: data['phone']);
                  });
                },
                icon: const Icon(Icons.person_add_alt),
                label: const Text('مشتری'))),
        const SizedBox(width: 8),
        Expanded(
            child: FilledButton.icon(
                onPressed: () async {
                  if (customers.isEmpty) {
                    showFeedback(context, 'ابتدا مشتری ثبت کنید.', error: true);
                    return;
                  }
                  final data = await _form('فاکتور فروش', [
                    ('customer', 'شناسه مشتری از فهرست'),
                    ('no', 'شماره فاکتور'),
                    ('date', 'تاریخ (YYYY-MM-DD)'),
                    ('title', 'شرح ردیف'),
                    ('quantity', 'مقدار (هزارم واحد)'),
                    ('price', 'بهای واحد (ریال)'),
                  ]);
                  if (data == null) return;
                  await _run(() async {
                    final id = await widget.store.createSalesInvoice(
                      companyId,
                      SalesInvoiceDraft(
                        customerId: int.tryParse(data['customer'] ?? '') ?? 0,
                        invoiceNo: data['no'] ?? '',
                        invoiceDate: data['date'] ?? '',
                        lines: [
                          SalesLineDraft(
                            title: data['title'] ?? '',
                            quantityMilli:
                                int.tryParse(data['quantity'] ?? '') ?? 0,
                            unitPriceRial:
                                int.tryParse(data['price'] ?? '') ?? 0,
                          )
                        ],
                      ),
                    );
                    await widget.store
                        .approveSalesInvoice(companyId, id, 'مدیر فروش');
                  });
                },
                icon: const Icon(Icons.receipt_long),
                label: const Text('فاکتور'))),
      ]),
      const SectionHeading('فهرست فاکتورها'),
      for (final invoice in invoices)
        ListTile(
          title: Text('${invoice['invoice_no']} — ${invoice['status']}'),
          subtitle: Text('${jalaliLabel(invoice['invoice_date'] as String?)} • '
              '${tomanLabel(invoice['total_rial'] as int)}'),
        ),
      const SectionHeading('مشتریان'),
      for (final customer in customers)
        ListTile(
          title: Text(customer['name'].toString()),
          subtitle:
              Text(tomanLabel((customer['credit_limit_rial'] as int?) ?? 0)),
        ),
    ]);
  }

  Widget _assetsTab() {
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () async {
                  final data = await _form('طبقه دارایی', [
                    ('name', 'نام طبقه'),
                    ('life', 'عمر مفید (ماه)'),
                  ]);
                  if (data == null) return;
                  await _run(() async {
                    await widget.store.addAssetCategory(companyId,
                        name: data['name'] ?? '',
                        usefulLifeMonths:
                            int.tryParse(data['life'] ?? '') ?? 60);
                  });
                },
                icon: const Icon(Icons.category_outlined),
                label: const Text('طبقه'))),
        const SizedBox(width: 8),
        Expanded(
            child: FilledButton.icon(
                onPressed: () async {
                  final data = await _form('دارایی ثابت جدید', [
                    ('category', 'شناسه طبقه'),
                    ('code', 'کد دارایی'),
                    ('title', 'عنوان دارایی'),
                    ('date', 'تاریخ تحصیل (YYYY-MM-DD)'),
                    ('cost', 'بهای تحصیل (ریال)'),
                    ('life', 'عمر مفید (ماه)'),
                  ]);
                  if (data == null) return;
                  await _run(() async {
                    await widget.store.createFixedAsset(
                      companyId,
                      AssetDraft(
                        categoryId: int.tryParse(data['category'] ?? '') ?? 0,
                        code: data['code'] ?? '',
                        title: data['title'] ?? '',
                        acquisitionDate: data['date'] ?? '',
                        costRial: int.tryParse(data['cost'] ?? '') ?? 0,
                        usefulLifeMonths: int.tryParse(data['life'] ?? '') ?? 0,
                        contractId: widget.contractId,
                      ),
                      approvedBy: 'مدیر مالی',
                    );
                  });
                },
                icon: const Icon(Icons.precision_manufacturing_outlined),
                label: const Text('دارایی'))),
      ]),
      for (final asset in assets)
        ListTile(
          title: Text('${asset['code']} — ${asset['title']}'),
          subtitle: Text('بها: ${tomanLabel(asset['cost_rial'] as int)} • '
              'استهلاک: ${tomanLabel((asset['accumulated_rial'] as int?) ?? 0)}'),
          trailing: IconButton(
            tooltip: 'ثبت استهلاک ماهانه',
            icon: const Icon(Icons.trending_down),
            onPressed: () async {
              final data = await _form('دوره استهلاک', [
                ('period', 'دوره (YYYY-MM)'),
              ]);
              if (data == null) return;
              await _run(() async {
                await widget.store.depreciateAsset(companyId,
                    assetId: asset['id'] as int, period: data['period'] ?? '');
              });
            },
          ),
        ),
    ]);
  }

  Widget _lettersTab() {
    return ListView(padding: const EdgeInsets.all(12), children: [
      FilledButton.icon(
        onPressed: () async {
          final data = await _form('ثبت نامه', [
            ('direction', 'جهت: IN یا OUT'),
            ('no', 'شماره نامه'),
            ('date', 'تاریخ (YYYY-MM-DD)'),
            ('subject', 'موضوع'),
            ('party', 'فرستنده یا گیرنده'),
          ]);
          if (data == null) return;
          await _run(() async {
            final direction = data['direction'] == 'OUT' ? 'OUT' : 'IN';
            await widget.store.registerLetter(
              companyId,
              direction: direction,
              letterNo: data['no'] ?? '',
              letterDate: data['date'] ?? '',
              subject: data['subject'] ?? '',
              contractId: widget.contractId,
              sender: direction == 'IN' ? data['party'] : null,
              receiver: direction == 'OUT' ? data['party'] : null,
            );
          });
        },
        icon: const Icon(Icons.mail_outline),
        label: const Text('ثبت نامه وارده/صادره'),
      ),
      const SectionHeading('بایگانی مکاتبات'),
      for (final letter in letters)
        ListTile(
          leading: Icon(letter['direction'] == 'IN'
              ? Icons.south_west
              : Icons.north_east),
          title: Text('${letter['letter_no']} — ${letter['subject']}'),
          subtitle: Text('${jalaliLabel(letter['letter_date'] as String?)} • '
              '${letter['status']}'),
          trailing: IconButton(
            tooltip: 'ارجاع',
            icon: const Icon(Icons.forward_to_inbox),
            onPressed: () async {
              final data = await _form('ارجاع نامه', [
                ('action', 'اقدام'),
                ('to', 'مقصد'),
              ]);
              if (data == null) return;
              await _run(() async {
                await widget.store.routeLetter(
                  companyId,
                  letterId: letter['id'] as int,
                  action: data['action'] ?? 'ارجاع',
                  routedTo: data['to'] ?? '',
                  actor: 'دبیرخانه',
                );
              });
            },
          ),
        ),
    ]);
  }

  Widget _periodsTab() {
    return ListView(padding: const EdgeInsets.all(12), children: [
      FilledButton.icon(
        onPressed: () async {
          final data = await _form('دوره مالی جدید', [
            ('title', 'عنوان دوره'),
            ('start', 'شروع (YYYY-MM-DD)'),
            ('end', 'پایان (YYYY-MM-DD)'),
          ]);
          if (data == null) return;
          await _run(() async {
            await widget.store.createFiscalPeriod(
              companyId,
              title: data['title'] ?? '',
              startDate: data['start'] ?? '',
              endDate: data['end'] ?? '',
            );
          });
        },
        icon: const Icon(Icons.event_available),
        label: const Text('تعریف دوره مالی'),
      ),
      if (reconciliation != null)
        VipCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(reconciliation!.balanced
                  ? 'دفتر کل متوازن است.'
                  : 'دفتر کل نامتوازن است!'),
              Text('اسناد عملیاتی ثبت‌شده: '
                  '${reconciliation!.postedRecords} از '
                  '${reconciliation!.totalOperationalRecords}'),
              Text('اسناد ناقص: ${reconciliation!.missing.length}'),
              if (reconciliation!.missing.isNotEmpty)
                TextButton(
                  onPressed: () => _run(() async {
                    await widget.store.rebuildOperationalPostings(companyId);
                  }),
                  child: const Text('بازسازی اسناد ناقص دفتر کل'),
                ),
            ],
          ),
        ),
      for (final period in periods)
        ListTile(
          title: Text(period['title'].toString()),
          subtitle: Text('${period['start_date']} تا ${period['end_date']} • '
              '${period['status']}'),
          trailing: period['status'] == 'OPEN'
              ? TextButton(
                  onPressed: () async {
                    await _run(() async {
                      await widget.store.closeFiscalPeriod(
                          companyId, period['id'] as int,
                          closedBy: 'مدیر مالی');
                    });
                  },
                  child: const Text('بستن دوره'))
              : null,
        ),
    ]);
  }

  Widget _syncTab() {
    return ListView(padding: const EdgeInsets.all(12), children: [
      TextField(
        controller: serverController,
        decoration: const InputDecoration(
            labelText: 'آدرس سرور (مثال: https://portal.example.com)'),
      ),
      TextField(
        controller: tokenController,
        obscureText: true,
        decoration: const InputDecoration(labelText: 'توکن نشست'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: syncing ? null : _syncNow,
        icon: const Icon(Icons.sync),
        label: Text(syncing ? 'در حال همگام‌سازی…' : 'همگام‌سازی با سرور'),
      ),
      const SectionHeading('صف ارسال'),
      for (final row in outbox.take(20))
        ListTile(
          dense: true,
          title: Text('${row['entity_type']} #${row['entity_id']}'),
          subtitle: Text('${row['status']} • تلاش ${row['attempts']}'),
        ),
      if (outbox.isEmpty) const Text('صف ارسال خالی است.'),
      const SectionHeading('تعارض‌های باز'),
      for (final conflict in conflicts)
        ListTile(
          dense: true,
          title: Text('${conflict['entity_type']} #${conflict['entity_id']}'),
          subtitle: Text(conflict['reason'].toString()),
          trailing: TextButton(
            onPressed: () => _run(() async {
              final engine = SyncEngine(
                widget.store,
                baseUri: Uri.parse('http://127.0.0.1'),
                token: '',
                companyId: companyId,
                deviceId: 'ui-device',
              );
              await engine.resolveConflict(
                  conflict['id'] as int, 'بررسی و حفظ نسخه محلی توسط کاربر');
              engine.close();
            }),
            child: const Text('رسیدگی'),
          ),
        ),
      const SectionHeading('کاربران و نقش‌ها'),
      for (final user in users)
        ListTile(
          dense: true,
          title: Text('${user['display_name']} (${user['username']})'),
          subtitle: Text('${user['role']} • ${user['status']}'),
          trailing: user['status'] == 'ACTIVE'
              ? TextButton(
                  onPressed: () => _run(() async {
                        await widget.store.setUserStatus(
                            companyId, user['id'] as int, 'SUSPENDED');
                      }),
                  child: const Text('تعلیق'))
              : TextButton(
                  onPressed: () => _run(() async {
                        await widget.store.setUserStatus(
                            companyId, user['id'] as int, 'ACTIVE');
                      }),
                  child: const Text('فعال‌سازی')),
        ),
      FilledButton.tonalIcon(
        onPressed: () async {
          final data = await _form('کاربر شرکت', [
            ('username', 'نام کاربری'),
            ('display', 'نام نمایشی'),
            ('role', 'نقش (مثال ACCOUNTANT)'),
            ('password', 'رمز عبور (حداقل ۸ نویسه)'),
          ]);
          if (data == null) return;
          await _run(() async {
            await widget.store.createCompanyUser(
              companyId,
              username: data['username'] ?? '',
              displayName: data['display'] ?? '',
              role: data['role'] ?? '',
              password: data['password'] ?? '',
            );
          });
        },
        icon: const Icon(Icons.person_add),
        label: const Text('افزودن کاربر'),
      ),
    ]);
  }
}
