import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/offline_store.dart';

class AuditHistoryScreen extends StatefulWidget {
  const AuditHistoryScreen({
    super.key,
    required this.store,
    required this.company,
  });

  final OfflineStore store;
  final Map<String, Object?> company;

  @override
  State<AuditHistoryScreen> createState() => _AuditHistoryScreenState();
}

class _AuditHistoryScreenState extends State<AuditHistoryScreen> {
  late Future<List<Map<String, Object?>>> _future;
  final TextEditingController _search = TextEditingController();

  int get _companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
    _search.addListener(() => setState(() {}));
  }

  void _load() => _future = widget.store.auditHistory(_companyId, limit: 500);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _text(Object? value) => (value ?? '').toString();

  String _actionLabel(String action) => switch (action) {
        'FINANCIAL_UPDATE' => 'ویرایش سند مالی',
        'FINANCIAL_DELETE' => 'حذف سند مالی',
        'FINANCIAL_CREATE' => 'ثبت سند مالی',
        'LOGIN' => 'ورود',
        'LOGOUT' => 'خروج',
        _ => action.isEmpty ? 'رویداد ثبت‌شده' : action,
      };

  String _entityLabel(String type) => switch (type) {
        'expenses' || 'EXPENSE' => 'هزینه',
        'receipts' || 'RECEIPT' => 'دریافت',
        'statements' || 'STATEMENT' => 'صورت‌وضعیت',
        'payments' || 'PAYMENT' => 'پرداخت',
        _ => type.isEmpty ? '—' : type,
      };

  Map<String, dynamic> _detail(Object? raw) {
    if (raw is! String || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } catch (_) {
      return const {};
    }
  }

  String _pretty(Object? value) {
    if (value == null) return '—';
    if (value is Map || value is List) {
      return const JsonEncoder.withIndent('  ').convert(value);
    }
    return value.toString();
  }

  Widget _detailBlock(String title, Object? value) {
    if (value == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 5),
          SelectableText(
            _pretty(value),
            textDirection: TextDirection.ltr,
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('تاریخچه تغییرات و حسابرسی'),
          actions: [
            IconButton(
              tooltip: 'بروزرسانی',
              onPressed: () => setState(_load),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: FutureBuilder<List<Map<String, Object?>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('بارگذاری تاریخچه انجام نشد: ${snapshot.error}'),
                ),
              );
            }
            final rows = snapshot.data ?? const [];
            final query = _search.text.trim().toLowerCase();
            final visible = rows.where((row) {
              if (query.isEmpty) return true;
              final detail = _detail(row['detail']);
              final haystack = [
                row['action'],
                row['entity_type'],
                row['entity_id'],
                row['created_at'],
                row['user_display_name'],
                row['username'],
                detail['actor'],
                detail['reason'],
                detail['requestKey'],
              ].join(' ').toLowerCase();
              return haystack.contains(query);
            }).toList();

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search_rounded),
                      hintText: 'جست‌وجو در رویداد، سند، کاربر یا دلیل',
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              onPressed: _search.clear,
                              icon: const Icon(Icons.close_rounded),
                            ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                  child: Row(
                    children: [
                      Text('نمایش ${visible.length} از ${rows.length} رویداد'),
                      const Spacer(),
                      const Text('فقط خواندنی',
                          style: TextStyle(color: Colors.green)),
                    ],
                  ),
                ),
                Expanded(
                  child: visible.isEmpty
                      ? const Center(
                          child: Text('رویدادی برای نمایش وجود ندارد.'))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                          itemCount: visible.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final row = visible[index];
                            final detail = _detail(row['detail']);
                            final userName = _text(row['user_display_name']).isNotEmpty
                                ? _text(row['user_display_name'])
                                : _text(detail['actor']).isNotEmpty
                                    ? _text(detail['actor'])
                                    : 'کاربر ثبت‌نشده / سیستم';
                            final entity = _entityLabel(_text(row['entity_type']));
                            return Card(
                              clipBehavior: Clip.antiAlias,
                              child: ExpansionTile(
                                leading: const CircleAvatar(
                                  child: Icon(Icons.history_rounded),
                                ),
                                title: Text(
                                  _actionLabel(_text(row['action'])),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800),
                                ),
                                subtitle: Text(
                                  '$entity • شناسه ${_text(row['entity_id'])}\n'
                                  '$userName • ${_text(row['created_at'])}',
                                ),
                                childrenPadding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 16),
                                children: [
                                  _detailBlock('دلیل تغییر', detail['reason']),
                                  _detailBlock('اطلاعات قبل', detail['before']),
                                  _detailBlock('اطلاعات بعد', detail['after']),
                                  _detailBlock(
                                      'شناسه درخواست', detail['requestKey']),
                                  _detailBlock('جزئیات کامل', detail),
                                  if (row['user_id'] == null)
                                    const Padding(
                                      padding: EdgeInsets.only(top: 12),
                                      child: Align(
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          'هویت حساب کاربری در این رویداد متصل نشده است.',
                                          style: TextStyle(
                                              color: Colors.orange, fontSize: 12),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
              ],
            );
          },
        ),
      );
}
