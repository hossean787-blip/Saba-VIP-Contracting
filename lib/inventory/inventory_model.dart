import '../finance/expense_catalog.dart';

/// Warehouse quantities are integer milli-units, never doubles.
const quantityScale = 1000;

enum ItemCategory {
  material('MATERIAL', 'مصالح'),
  equipment('EQUIPMENT', 'تجهیزات'),
  consumable('CONSUMABLE', 'مصرفی'),
  other('OTHER', 'سایر');

  const ItemCategory(this.code, this.title);
  final String code, title;

  static ItemCategory? byCode(String code) {
    for (final item in values) {
      if (item.code == code) return item;
    }
    return null;
  }
}

enum StockDirection {
  inbound('IN', 'ورود به انبار'),
  outbound('OUT', 'خروج از انبار');

  const StockDirection(this.code, this.title);
  final String code, title;

  static StockDirection? byCode(String code) {
    for (final item in values) {
      if (item.code == code) return item;
    }
    return null;
  }
}

enum PurchaseStatus {
  draft('DRAFT', 'پیش‌نویس'),
  approved('APPROVED', 'تأییدشده'),
  received('RECEIVED', 'دریافت‌شده'),
  cancelled('CANCELLED', 'لغوشده');

  const PurchaseStatus(this.code, this.title);
  final String code, title;

  static PurchaseStatus? byCode(String code) {
    for (final item in values) {
      if (item.code == code) return item;
    }
    return null;
  }
}

/// Only these ledger expense categories can back a purchase order.
const purchaseCategoryCodes = <String>[
  'materials',
  'equipment_purchase',
  'transport',
  'equipment_rental',
  'food',
  'other',
];

List<ExpenseCategory> get purchaseCategories => [
      for (final code in purchaseCategoryCodes)
        if (expenseCategoryByCode(code) case final category?) category,
    ];

/// Parse a user quantity such as ۱۲٫۵ or 3.25 into milli-units.
int? parseQuantityMilli(String raw) {
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  final normalized = raw
      .replaceAllMapped(RegExp(r'[۰-۹٠-٩]'), (m) {
        final c = m[0]!;
        final p = persian.indexOf(c);
        return (p >= 0 ? p : arabic.indexOf(c)).toString();
      })
      .replaceAll('٫', '.')
      .replaceAll(RegExp(r'[,٬،\s]'), '')
      .trim();
  final match = RegExp(r'^(\d{1,12})(?:\.(\d{1,3}))?$').firstMatch(normalized);
  if (match == null) return null;
  final whole = int.parse(match.group(1)!);
  final fraction = (match.group(2) ?? '').padRight(3, '0');
  final milli =
      whole * quantityScale + (fraction.isEmpty ? 0 : int.parse(fraction));
  return milli > 0 ? milli : null;
}

String quantityLabel(int milli) {
  final negative = milli < 0;
  final abs = milli.abs();
  final whole = (abs ~/ quantityScale).toString();
  final fraction = (abs % quantityScale).toString().padLeft(3, '0');
  final groupedWhole =
      whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '٬');
  final trimmedFraction = fraction.replaceFirst(RegExp(r'0+$'), '');
  final body =
      trimmedFraction.isEmpty ? groupedWhole : '$groupedWhole.$trimmedFraction';
  return negative ? '−$body' : body;
}

/// Money of one line, rounded half-up to whole RIAL.
int lineTotalRial({required int quantityMilli, required int unitPriceRial}) {
  if (quantityMilli <= 0 || unitPriceRial <= 0) {
    throw ArgumentError('مقدار و بهای واحد باید مثبت باشند.');
  }
  if (quantityMilli > 1000000000000 || unitPriceRial > 100000000000000) {
    throw ArgumentError('مقدار یا بهای واحد از حد مجاز بیشتر است.');
  }
  return (quantityMilli * unitPriceRial + 500) ~/ quantityScale;
}

class PurchaseLineDraft {
  const PurchaseLineDraft(
      {required this.itemId,
      required this.quantityMilli,
      required this.unitPriceRial});
  final int itemId, quantityMilli, unitPriceRial;

  String? validate() {
    if (itemId <= 0) return 'کالای هر ردیف را انتخاب کنید.';
    if (quantityMilli <= 0) return 'مقدار هر ردیف باید مثبت باشد.';
    if (unitPriceRial <= 0) return 'بهای واحد هر ردیف باید مثبت باشد.';
    return null;
  }

  int get totalRial =>
      lineTotalRial(quantityMilli: quantityMilli, unitPriceRial: unitPriceRial);
}

int purchaseOrderTotal(List<PurchaseLineDraft> lines) =>
    lines.fold<int>(0, (sum, line) => sum + line.totalRial);

String? validatePurchaseOrder({
  required String orderNo,
  required String date,
  required String supplierName,
  required String categoryCode,
  required List<PurchaseLineDraft> lines,
}) {
  if (orderNo.trim().isEmpty) return 'شماره سفارش خرید الزامی است.';
  if (orderNo.trim().length > 60) return 'شماره سفارش خرید بیش از حد بلند است.';
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date.trim())) {
    return 'تاریخ سفارش معتبر نیست.';
  }
  if (supplierName.trim().length < 2) return 'نام تأمین‌کننده الزامی است.';
  if (!purchaseCategoryCodes.contains(categoryCode)) {
    return 'سرفصل هزینه سفارش معتبر نیست.';
  }
  if (lines.isEmpty) return 'حداقل یک ردیف کالا برای سفارش لازم است.';
  final items = <int>{};
  for (final line in lines) {
    final problem = line.validate();
    if (problem != null) return problem;
    if (!items.add(line.itemId))
      return 'هر کالا فقط یک بار در سفارش تکرار شود.';
  }
  return null;
}
