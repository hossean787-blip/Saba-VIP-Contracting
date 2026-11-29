import 'package:flutter/material.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/offline_store.dart';
import '../data/subcontractor_store.dart';
import '../finance/subcontractor_model.dart';
import '../widgets/ui.dart';

/// Read-only subcontractor exposure: recognized subcontract expenses versus the
/// payments allocated to them. It never creates or edits a financial record.
class SubcontractorsScreen extends StatefulWidget {
  const SubcontractorsScreen({
    super.key,
    required this.store,
    required this.companyId,
    required this.contractId,
  });
  final OfflineStore store;
  final int companyId;
  final int contractId;

  @override
  State<SubcontractorsScreen> createState() => _SubcontractorsScreenState();
}

class _SubcontractorsScreenState extends State<SubcontractorsScreen> {
  late Future<SubcontractorSnapshot> future;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store.subcontractors(
      companyId: widget.companyId, contractId: widget.contractId);

  Future<void> _refresh() async {
    setState(_load);
    await future;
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
          title: const Text('پیمانکاران جزء'),
          actions: [
            IconButton(
                onPressed: _refresh,
                tooltip: 'به‌روزرسانی',
                icon: const Icon(Icons.refresh)),
          ],
        ),
        body: FutureBuilder<SubcontractorSnapshot>(
          future: future,
          builder: (context, state) {
            if (state.hasError) {
              return Center(
                  child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text('بارگذاری پیمانکاران جزء ممکن نشد: ${state.error}'),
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
                  const Text('تعهد و پرداخت پیمانکاران جزء',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text(
                    'این صفحه از هزینه‌های دسته «پیمانکار جزء» همین قرارداد '
                    'و پرداخت‌های تخصیص‌یافته به آن‌ها ساخته می‌شود؛ '
                    'سند جدیدی ایجاد نمی‌کند.',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 15),
                  Row(children: [
                    Expanded(
                        child: _metric('هزینه شناسایی‌شده', data.recognizedRial,
                            champagne)),
                    const SizedBox(width: 10),
                    Expanded(child: _metric('پرداخت‌شده', data.paidRial, mint)),
                  ]),
                  const SizedBox(height: 10),
                  _metric('مانده تعهد پرداخت‌نشده', data.outstandingRial,
                      const Color(0xFFFFB1A4)),
                  const SizedBox(height: 22),
                  const SectionHeading('ریز پیمانکاران'),
                  const SizedBox(height: 10),
                  if (data.isEmpty)
                    const EmptyView(
                      title: 'پیمانکاری ثبت نشده',
                      subtitle:
                          'برای ثبت تعهد، در بخش هزینه‌ها دسته «پیمانکار جزء» را '
                          'با نام پیمانکار و موضوع کار انتخاب کنید.',
                      icon: Icons.engineering_outlined,
                    ),
                  for (final item in data.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: VipCard(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Expanded(
                                    child: Text(item.name,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            fontSize: 15))),
                                Text('${item.expenseCount} سند',
                                    style: const TextStyle(
                                        fontSize: 11, color: muted)),
                              ]),
                              const SizedBox(height: 9),
                              LinearProgressIndicator(
                                value: item.recognizedRial == 0
                                    ? 0
                                    : item.paidRial / item.recognizedRial,
                                minHeight: 6,
                                backgroundColor: panelLight,
                                color: item.outstandingRial == 0
                                    ? mint
                                    : champagne,
                              ),
                              const SizedBox(height: 9),
                              Text('تعهد شناسایی‌شده: ' +
                                  tomanLabel(item.recognizedRial)),
                              Text('پرداخت‌شده: ' + tomanLabel(item.paidRial),
                                  style: const TextStyle(color: mint)),
                              Text('مانده: ' + tomanLabel(item.outstandingRial),
                                  style: const TextStyle(
                                      color: champagne,
                                      fontWeight: FontWeight.w700)),
                            ]),
                      ),
                    ),
                  const SizedBox(height: 14),
                  const Text(
                    'پرداخت‌ها همان پرداخت‌های واقعی ثبت‌شده در دفتر هزینه‌ها '
                    'هستند و ممکن است میان چند هزینه مشترک باشند. '
                    'این گزارش جایگزین صورت‌وضعیت یا رضایت‌نامه پیمانکار جزء نیست.',
                    style: TextStyle(color: muted, fontSize: 12, height: 1.6),
                  ),
                ],
              ),
            );
          },
        ),
      );
}
