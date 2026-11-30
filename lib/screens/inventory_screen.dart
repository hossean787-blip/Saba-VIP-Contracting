import 'package:flutter/material.dart';
import '../core/brand.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/inventory_store.dart';
import '../data/offline_store.dart';
import '../finance/payment_method.dart';
import '../inventory/inventory_model.dart';
import '../widgets/date_field.dart';
import '../widgets/ui.dart';

/// Company-scoped warehouse and purchasing workspace. Purchase receipts post a
/// real expense (and optional allocated payment); stock issues never create a
/// second expense, so cost is not double counted.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen(
      {super.key,
      required this.store,
      required this.company,
      required this.contractId});
  final OfflineStore store;
  final Map<String, Object?> company;
  final int contractId;

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> {
  late Future<InventorySnapshot> future;

  int get companyId => widget.company['id'] as int;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => future = widget.store.inventorySnapshot(companyId);

  Future<void> _afterSheet(Future<bool?> pending) async {
    final changed = await pending;
    if (changed == true && mounted) setState(_load);
  }

  Future<void> _newItem() => _afterSheet(showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ItemSheet(store: widget.store, companyId: companyId)));

  Future<void> _newWarehouse() => _afterSheet(showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) =>
          _WarehouseSheet(store: widget.store, companyId: companyId)));

  Future<void> _movement(
          StockDirection direction, InventorySnapshot snapshot) =>
      _afterSheet(showModalBottomSheet<bool>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (_) => _MovementSheet(
                store: widget.store,
                companyId: companyId,
                contractId: widget.contractId,
                direction: direction,
                items: snapshot.items,
                warehouses: snapshot.warehouses,
              )));

  Future<void> _newOrder(InventorySnapshot snapshot) =>
      _afterSheet(showModalBottomSheet<bool>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (_) => _PurchaseSheet(
                store: widget.store,
                companyId: companyId,
                contractId: widget.contractId,
                items: snapshot.items,
                warehouses: snapshot.warehouses,
              )));

  Future<void> _receive(PurchaseOrderView order) =>
      _afterSheet(showModalBottomSheet<bool>(
          context: context,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (_) => _ReceiveSheet(
              store: widget.store, companyId: companyId, order: order)));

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

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text(productNameFa),
            bottom: const TabBar(tabs: [
              Tab(text: 'موجودی'),
              Tab(text: 'گردش انبار'),
              Tab(text: 'خرید'),
            ]),
          ),
          body: FutureBuilder<InventorySnapshot>(
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                    child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                      'خواندن اطلاعات انبار انجام نشد: ${snapshot.error}',
                      textAlign: TextAlign.center),
                ));
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = snapshot.data!;
              return TabBarView(children: [
                _balancesTab(data),
                _movementsTab(data),
                _ordersTab(data),
              ]);
            },
          ),
        ),
      );

  Widget _balancesTab(InventorySnapshot data) {
    final low = data.items.where((item) => item.belowMinimum).length;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
      children: [
        VipCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('موجودی کالا در همه انبارها',
                style: TextStyle(color: muted)),
            const SizedBox(height: 10),
            Text('${data.items.length} کالا • ${data.warehouses.length} انبار',
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w800, color: ivory)),
            if (low > 0) ...[
              const SizedBox(height: 8),
              Text('$low کالا زیر حداقل موجودی است.',
                  style: const TextStyle(color: champagne, fontSize: 12)),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
              onPressed: _newItem,
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('کالای جدید')),
          OutlinedButton.icon(
              onPressed: _newWarehouse,
              icon: const Icon(Icons.warehouse_outlined),
              label: const Text('انبار جدید')),
        ]),
        const SizedBox(height: 18),
        if (data.items.isEmpty)
          const EmptyView(
              title: 'کالایی تعریف نشده',
              subtitle:
                  'ابتدا کالا و انبار را تعریف کنید، سپس ورود و خروج را ثبت کنید.',
              icon: Icons.inventory_2_outlined),
        for (final item in data.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: VipCard(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Icon(
                    item.category == ItemCategory.equipment
                        ? Icons.precision_manufacturing_outlined
                        : Icons.inventory_2_outlined,
                    color: item.belowMinimum ? champagne : mint),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(item.name,
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('کد ${item.code} • ${item.category.title}',
                          style: const TextStyle(fontSize: 11, color: muted)),
                    ])),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${quantityLabel(item.balanceMilli)} ${item.unit}',
                      style: TextStyle(
                          color: item.belowMinimum ? champagne : ivory,
                          fontWeight: FontWeight.w700)),
                  if (item.minStockMilli > 0)
                    Text('حداقل ${quantityLabel(item.minStockMilli)}',
                        style: const TextStyle(fontSize: 10, color: muted)),
                ]),
              ]),
            ),
          ),
      ],
    );
  }

  Widget _movementsTab(InventorySnapshot data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => _movement(StockDirection.inbound, data),
                icon: const Icon(Icons.move_to_inbox_outlined),
                label: const Text('ثبت ورود')),
            OutlinedButton.icon(
                onPressed: () => _movement(StockDirection.outbound, data),
                icon: const Icon(Icons.outbox_outlined),
                label: const Text('ثبت خروج')),
          ]),
          const SizedBox(height: 8),
          const Text(
              'ورود خرید، هزینه را از مسیر سفارش خرید ثبت می‌کند. خروج و ورود دستی فقط موجودی را جابه‌جا می‌کند و هزینه دوباره نمی‌سازد.',
              style: TextStyle(fontSize: 12, color: muted, height: 1.6)),
          const SizedBox(height: 16),
          if (data.movements.isEmpty)
            const EmptyView(
                title: 'گردشی ثبت نشده',
                subtitle: 'ورود و خروج کالا را از دکمه‌های بالا ثبت کنید.',
                icon: Icons.swap_vert_rounded),
          for (final row in data.movements)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: VipCard(
                padding: const EdgeInsets.all(13),
                child: Row(children: [
                  Icon(
                      row['direction'] == 'IN'
                          ? Icons.south_west_rounded
                          : Icons.north_east_rounded,
                      color: row['direction'] == 'IN' ? mint : champagne),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(row['item_name'].toString(),
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                        Text(
                            '${row['warehouse_name']} • ${row['contract_title']} • ${jalaliLabel(row['movement_date']?.toString())}',
                            maxLines: 2,
                            style: const TextStyle(fontSize: 11, color: muted)),
                      ])),
                  Text(
                      '${row['direction'] == 'IN' ? '+' : '−'}${quantityLabel(row['quantity_milli'] as int)} ${row['unit']}',
                      style: TextStyle(
                          color: row['direction'] == 'IN' ? mint : champagne,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)),
                ]),
              ),
            ),
        ],
      );

  Widget _ordersTab(InventorySnapshot data) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 40),
        children: [
          FilledButton.icon(
              onPressed: () => _newOrder(data),
              icon: const Icon(Icons.add_shopping_cart_outlined),
              label: const Text('سفارش خرید جدید')),
          const SizedBox(height: 8),
          const Text(
              'دریافت سفارش، هزینه خرید را شناسایی و موجودی انبار را افزایش می‌دهد؛ پرداخت اختیاری به همان هزینه متصل می‌شود.',
              style: TextStyle(fontSize: 12, color: muted, height: 1.6)),
          const SizedBox(height: 16),
          if (data.orders.isEmpty)
            const EmptyView(
                title: 'سفارش خریدی ثبت نشده',
                subtitle: 'با دکمه بالا اولین سفارش خرید را بسازید.',
                icon: Icons.shopping_cart_outlined),
          for (final order in data.orders)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: VipCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                            child: Text('سفارش ${order.orderNo}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold))),
                        Text(order.status.title,
                            style: TextStyle(
                                fontSize: 11,
                                color: order.status == PurchaseStatus.received
                                    ? mint
                                    : order.status == PurchaseStatus.cancelled
                                        ? muted
                                        : champagne)),
                      ]),
                      const SizedBox(height: 4),
                      Text(
                          '${order.supplierName} • ${order.warehouseName} • ${jalaliLabel(order.date)}',
                          style: const TextStyle(fontSize: 11, color: muted)),
                      const SizedBox(height: 6),
                      for (final line in order.lines)
                        Text(
                            '• ${line.itemName}: ${quantityLabel(line.quantityMilli)} ${line.unit} × ${tomanLabel(line.unitPriceRial)}',
                            style: const TextStyle(fontSize: 11)),
                      const SizedBox(height: 7),
                      Row(children: [
                        Expanded(
                            child: Text(
                                'جمع سفارش: ${tomanLabel(order.totalRial)}',
                                style: const TextStyle(color: champagne))),
                        if (order.status == PurchaseStatus.draft) ...[
                          TextButton(
                              onPressed: () => _run(
                                  () => widget.store.approvePurchaseOrder(
                                      companyId, order.id),
                                  'سفارش خرید تأیید شد.'),
                              child: const Text('تأیید')),
                          TextButton(
                              onPressed: () => _run(
                                  () => widget.store
                                      .cancelPurchaseOrder(companyId, order.id),
                                  'سفارش خرید لغو شد.'),
                              child: const Text('لغو')),
                        ],
                        if (order.status == PurchaseStatus.approved)
                          FilledButton(
                              onPressed: () => _receive(order),
                              child: const Text('دریافت و ورود انبار')),
                      ]),
                    ]),
              ),
            ),
        ],
      );
}

class _ItemSheet extends StatefulWidget {
  const _ItemSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_ItemSheet> createState() => _ItemSheetState();
}

class _ItemSheetState extends State<_ItemSheet> {
  final formKey = GlobalKey<FormState>();
  final code = TextEditingController();
  final name = TextEditingController();
  final unit = TextEditingController(text: 'عدد');
  final minStock = TextEditingController();
  ItemCategory category = ItemCategory.material;
  bool saving = false;

  Future<void> _save() async {
    if (saving || !formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final minimum =
          minStock.text.trim().isEmpty ? 0 : parseQuantityMilli(minStock.text);
      if (minimum == null) throw ArgumentError('حداقل موجودی معتبر نیست.');
      await widget.store.addInventoryItem(widget.companyId,
          code: code.text,
          name: name.text,
          unit: unit.text,
          category: category,
          minStockMilli: minimum);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        showFeedback(context, 'ثبت کالا انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'تعریف کالای انبار',
        child: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
                controller: code,
                decoration: const InputDecoration(labelText: 'کد کالا *'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'کد الزامی است' : null),
            const SizedBox(height: 11),
            TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'نام کالا *'),
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'نام کالا الزامی است'
                    : null),
            const SizedBox(height: 11),
            DropdownButtonFormField<ItemCategory>(
                initialValue: category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'گروه کالا'),
                items: [
                  for (final item in ItemCategory.values)
                    DropdownMenuItem(value: item, child: Text(item.title)),
                ],
                onChanged: (value) =>
                    setState(() => category = value ?? ItemCategory.material)),
            const SizedBox(height: 11),
            TextFormField(
                controller: unit,
                decoration: const InputDecoration(
                    labelText: 'واحد شمارش * (عدد، متر، کیلو)'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'واحد الزامی است' : null),
            const SizedBox(height: 11),
            TextFormField(
                controller: minStock,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'حداقل موجودی هشدار (اختیاری)')),
            const SizedBox(height: 18),
            FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'در حال ذخیره...' : 'ثبت کالا')),
          ]),
        ),
      );
}

class _WarehouseSheet extends StatefulWidget {
  const _WarehouseSheet({required this.store, required this.companyId});
  final OfflineStore store;
  final int companyId;
  @override
  State<_WarehouseSheet> createState() => _WarehouseSheetState();
}

class _WarehouseSheetState extends State<_WarehouseSheet> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final location = TextEditingController();
  bool saving = false;

  Future<void> _save() async {
    if (saving || !formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await widget.store.addWarehouse(widget.companyId,
          name: name.text, location: location.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        showFeedback(context, 'ثبت انبار انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'تعریف انبار',
        child: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'نام انبار *'),
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'نام انبار الزامی است'
                    : null),
            const SizedBox(height: 11),
            TextFormField(
                controller: location,
                decoration:
                    const InputDecoration(labelText: 'موقعیت (اختیاری)')),
            const SizedBox(height: 18),
            FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'در حال ذخیره...' : 'ثبت انبار')),
          ]),
        ),
      );
}

class _MovementSheet extends StatefulWidget {
  const _MovementSheet({
    required this.store,
    required this.companyId,
    required this.contractId,
    required this.direction,
    required this.items,
    required this.warehouses,
  });
  final OfflineStore store;
  final int companyId, contractId;
  final StockDirection direction;
  final List<InventoryBalance> items;
  final List<Map<String, Object?>> warehouses;
  @override
  State<_MovementSheet> createState() => _MovementSheetState();
}

class _MovementSheetState extends State<_MovementSheet> {
  final formKey = GlobalKey<FormState>();
  final quantity = TextEditingController();
  final cost = TextEditingController();
  final counterparty = TextEditingController();
  final reference = TextEditingController();
  int? warehouseId;
  int? itemId;
  late String date;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
    warehouseId =
        widget.warehouses.isEmpty ? null : widget.warehouses.first['id'] as int;
    itemId = widget.items.isEmpty ? null : widget.items.first.itemId;
  }

  Future<void> _save() async {
    if (saving || !formKey.currentState!.validate()) return;
    final qty = parseQuantityMilli(quantity.text);
    if (qty == null || warehouseId == null || itemId == null) {
      showFeedback(context, 'مقدار، کالا و انبار را کامل کنید.', error: true);
      return;
    }
    setState(() => saving = true);
    try {
      final unitCost = widget.direction == StockDirection.inbound
          ? tomanToRial(cost.text, allowZero: false)
          : 0;
      if (widget.direction == StockDirection.inbound && unitCost == null) {
        throw ArgumentError('بهای واحد ورود را وارد کنید.');
      }
      await widget.store.addStockMovement(widget.companyId, widget.contractId,
          warehouseId: warehouseId!,
          itemId: itemId!,
          direction: widget.direction,
          quantityMilli: qty,
          date: date,
          unitCostRial: unitCost ?? 0,
          counterparty: counterparty.text,
          referenceNo: reference.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        showFeedback(context, 'ثبت جابجایی انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: widget.direction.title,
        child: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
                initialValue: warehouseId,
                decoration: const InputDecoration(labelText: 'انبار *'),
                items: [
                  for (final row in widget.warehouses)
                    DropdownMenuItem(
                        value: row['id'] as int,
                        child: Text(row['name'].toString())),
                ],
                onChanged: (value) => setState(() => warehouseId = value)),
            const SizedBox(height: 11),
            DropdownButtonFormField<int>(
                initialValue: itemId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'کالا *'),
                items: [
                  for (final item in widget.items)
                    DropdownMenuItem(
                        value: item.itemId,
                        child: Text('${item.name} (${item.unit})',
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (value) => setState(() => itemId = value)),
            const SizedBox(height: 11),
            TextFormField(
                controller: quantity,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'مقدار * (تا سه رقم اعشار)'),
                validator: (value) => parseQuantityMilli(value ?? '') == null
                    ? 'مقدار معتبر وارد کنید'
                    : null),
            const SizedBox(height: 11),
            if (widget.direction == StockDirection.inbound) ...[
              TextFormField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  decoration:
                      const InputDecoration(labelText: 'بهای واحد (تومان) *'),
                  validator: (value) =>
                      tomanToRial(value ?? '', allowZero: false) == null
                          ? 'بهای واحد معتبر نیست'
                          : null),
              const SizedBox(height: 11),
            ],
            JalaliDateField(
                label: 'تاریخ جابجایی',
                value: date,
                onChanged: (value) {
                  if (value != null) setState(() => date = value);
                }),
            const SizedBox(height: 11),
            TextFormField(
                controller: counterparty,
                decoration: const InputDecoration(
                    labelText: 'طرف حساب / تحویل‌گیرنده (اختیاری)')),
            const SizedBox(height: 11),
            TextFormField(
                controller: reference,
                decoration:
                    const InputDecoration(labelText: 'شماره حواله (اختیاری)')),
            const SizedBox(height: 18),
            FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'در حال ذخیره...' : 'ثبت جابجایی')),
          ]),
        ),
      );
}

class _LineEdit {
  _LineEdit();
  int? itemId;
  final quantity = TextEditingController();
  final price = TextEditingController();
  void dispose() {
    quantity.dispose();
    price.dispose();
  }
}

class _PurchaseSheet extends StatefulWidget {
  const _PurchaseSheet({
    required this.store,
    required this.companyId,
    required this.contractId,
    required this.items,
    required this.warehouses,
  });
  final OfflineStore store;
  final int companyId, contractId;
  final List<InventoryBalance> items;
  final List<Map<String, Object?>> warehouses;
  @override
  State<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends State<_PurchaseSheet> {
  final formKey = GlobalKey<FormState>();
  final orderNo = TextEditingController();
  final supplier = TextEditingController();
  final memo = TextEditingController();
  final lines = <_LineEdit>[_LineEdit()];
  int? warehouseId;
  String categoryCode = 'materials';
  late String date;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
    warehouseId =
        widget.warehouses.isEmpty ? null : widget.warehouses.first['id'] as int;
  }

  @override
  void dispose() {
    for (final line in lines) {
      line.dispose();
    }
    orderNo.dispose();
    supplier.dispose();
    memo.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (saving || !formKey.currentState!.validate()) return;
    if (warehouseId == null) {
      showFeedback(context, 'ابتدا انبار را انتخاب کنید.', error: true);
      return;
    }
    final drafts = <PurchaseLineDraft>[];
    for (final line in lines) {
      final quantity = parseQuantityMilli(line.quantity.text);
      final price = tomanToRial(line.price.text, allowZero: false);
      if (line.itemId == null || quantity == null || price == null) {
        showFeedback(context, 'ردیف‌های کالا را کامل کنید.', error: true);
        return;
      }
      drafts.add(PurchaseLineDraft(
          itemId: line.itemId!, quantityMilli: quantity, unitPriceRial: price));
    }
    setState(() => saving = true);
    try {
      await widget.store.createPurchaseOrder(
          widget.companyId, widget.contractId,
          orderNo: orderNo.text,
          date: date,
          warehouseId: warehouseId!,
          supplierName: supplier.text,
          categoryCode: categoryCode,
          lines: drafts,
          memo: memo.text);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        showFeedback(context, 'ثبت سفارش انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        wide: true,
        title: 'سفارش خرید جدید',
        child: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
                controller: orderNo,
                decoration: const InputDecoration(labelText: 'شماره سفارش *'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'شماره الزامی است' : null),
            const SizedBox(height: 11),
            TextFormField(
                controller: supplier,
                decoration: const InputDecoration(labelText: 'تأمین‌کننده *'),
                validator: (value) => (value ?? '').trim().length < 2
                    ? 'نام تأمین‌کننده الزامی است'
                    : null),
            const SizedBox(height: 11),
            DropdownButtonFormField<int>(
                initialValue: warehouseId,
                decoration: const InputDecoration(labelText: 'انبار تحویل *'),
                items: [
                  for (final row in widget.warehouses)
                    DropdownMenuItem(
                        value: row['id'] as int,
                        child: Text(row['name'].toString())),
                ],
                onChanged: (value) => setState(() => warehouseId = value)),
            const SizedBox(height: 11),
            DropdownButtonFormField<String>(
                initialValue: categoryCode,
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'سرفصل هزینه خرید'),
                items: [
                  for (final category in purchaseCategories)
                    DropdownMenuItem(
                        value: category.code,
                        child: Text(category.name,
                            overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (value) =>
                    setState(() => categoryCode = value ?? 'materials')),
            const SizedBox(height: 11),
            JalaliDateField(
                label: 'تاریخ سفارش',
                value: date,
                onChanged: (value) {
                  if (value != null) setState(() => date = value);
                }),
            const SizedBox(height: 14),
            const SectionHeading('ردیف‌های کالا'),
            const SizedBox(height: 8),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: VipCard(
                  padding: const EdgeInsets.all(11),
                  child: Column(children: [
                    DropdownButtonFormField<int>(
                        initialValue: line.itemId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'کالا *'),
                        items: [
                          for (final item in widget.items)
                            DropdownMenuItem(
                                value: item.itemId,
                                child: Text('${item.name} (${item.unit})',
                                    overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (value) =>
                            setState(() => line.itemId = value)),
                    const SizedBox(height: 9),
                    Row(children: [
                      Expanded(
                          child: TextFormField(
                              controller: line.quantity,
                              keyboardType: TextInputType.number,
                              decoration:
                                  const InputDecoration(labelText: 'مقدار *'),
                              validator: (value) =>
                                  parseQuantityMilli(value ?? '') == null
                                      ? 'نامعتبر'
                                      : null)),
                      const SizedBox(width: 8),
                      Expanded(
                          child: TextFormField(
                              controller: line.price,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                  labelText: 'بهای واحد (تومان) *'),
                              validator: (value) =>
                                  tomanToRial(value ?? '', allowZero: false) ==
                                          null
                                      ? 'نامعتبر'
                                      : null)),
                    ]),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                          onPressed: lines.length == 1
                              ? null
                              : () => setState(() {
                                    line.dispose();
                                    lines.remove(line);
                                  }),
                          icon:
                              const Icon(Icons.remove_circle_outline, size: 17),
                          label: const Text('حذف ردیف')),
                    ),
                  ]),
                ),
              ),
            OutlinedButton.icon(
                onPressed: () => setState(() => lines.add(_LineEdit())),
                icon: const Icon(Icons.add),
                label: const Text('افزودن ردیف')),
            const SizedBox(height: 11),
            TextFormField(
                controller: memo,
                maxLines: 2,
                decoration:
                    const InputDecoration(labelText: 'توضیحات (اختیاری)')),
            const SizedBox(height: 18),
            FilledButton.icon(
                onPressed: saving ? null : _save,
                icon: const Icon(Icons.check),
                label: Text(saving ? 'در حال ذخیره...' : 'ثبت سفارش خرید')),
          ]),
        ),
      );
}

class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet(
      {required this.store, required this.companyId, required this.order});
  final OfflineStore store;
  final int companyId;
  final PurchaseOrderView order;
  @override
  State<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends State<_ReceiveSheet> {
  final amount = TextEditingController();
  late String date;
  String paymentMethod = 'TRANSFER';
  bool payNow = false;
  bool payFull = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    date = isoDay(DateTime.now());
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (saving) return;
    final paid = !payNow
        ? 0
        : payFull
            ? widget.order.totalRial
            : tomanToRial(amount.text, allowZero: false);
    if (payNow && paid == null) {
      showFeedback(context, 'مبلغ پرداخت معتبر نیست.', error: true);
      return;
    }
    if (payNow && paid == 0) {
      showFeedback(context, 'مبلغ پرداخت معتبر نیست.', error: true);
      return;
    }
    setState(() => saving = true);
    try {
      await widget.store.receivePurchaseOrder(widget.companyId, widget.order.id,
          date: date, paidRial: paid ?? 0, paymentMethod: paymentMethod);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted)
        showFeedback(context, 'دریافت سفارش انجام نشد: $error', error: true);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _SheetShell(
        title: 'دریافت سفارش ${widget.order.orderNo}',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          VipCard(
              child: Text(
                  'جمع سفارش: ${tomanLabel(widget.order.totalRial)}\n'
                  'همه ردیف‌ها به انبار ${widget.order.warehouseName} وارد و هزینه خرید شناسایی می‌شود.',
                  style: const TextStyle(height: 1.7))),
          const SizedBox(height: 13),
          JalaliDateField(
              label: 'تاریخ دریافت',
              value: date,
              onChanged: (value) {
                if (value != null) setState(() => date = value);
              }),
          const SizedBox(height: 7),
          CheckboxListTile(
              value: payNow,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: const Text('ثبت پرداخت هم‌زمان'),
              subtitle:
                  const Text('بدون تیک، خرید به‌صورت پرداخت‌نشده ثبت می‌شود.'),
              onChanged: saving
                  ? null
                  : (value) => setState(() => payNow = value ?? false)),
          if (payNow) ...[
            DropdownButtonFormField<String>(
                initialValue: paymentMethod,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'روش پرداخت'),
                items: [
                  for (final method in paymentMethods.entries)
                    DropdownMenuItem(
                        value: method.key, child: Text(method.value)),
                ],
                onChanged: (value) =>
                    setState(() => paymentMethod = value ?? 'TRANSFER')),
            CheckboxListTile(
                value: payFull,
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: const Text('پرداخت کامل مبلغ سفارش'),
                onChanged: saving
                    ? null
                    : (value) => setState(() => payFull = value ?? true)),
            if (!payFull)
              TextFormField(
                  controller: amount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'مبلغ پرداخت (تومان) *')),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
              onPressed: saving ? null : _save,
              icon: const Icon(Icons.inventory_outlined),
              label: Text(saving ? 'در حال ثبت...' : 'دریافت و ثبت هزینه')),
        ]),
      );
}

class _SheetShell extends StatelessWidget {
  const _SheetShell(
      {required this.title, required this.child, this.wide = false});
  final String title;
  final Widget child;
  final bool wide;
  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: wide ? 640 : 520),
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
        ),
      );
}
