/// Contract guarantees (ضمانت‌نامه‌ها): bank/insurance instruments that secure
/// performance, advance payment or retention. A guarantee is a contingent
/// obligation, not a cash receipt, expense or contract amount.
const int maxGuaranteeRial = 9223372036854775807;

class GuaranteeType {
  const GuaranteeType(this.code, this.label);
  final String code;
  final String label;
}

const guaranteeTypes = <GuaranteeType>[
  GuaranteeType('performance', 'حسن انجام کار / حسن اجرای تعهدات'),
  GuaranteeType('advance', 'پیش‌پرداخت'),
  GuaranteeType('retention', 'سپرده حسن انجام کار'),
  GuaranteeType('other', 'سایر تضمین‌ها'),
];

String guaranteeTypeLabel(String code) {
  for (final type in guaranteeTypes) {
    if (type.code == code) return type.label;
  }
  return 'نامشخص';
}

const guaranteeStatusLabels = <String, String>{
  'ACTIVE': 'فعال',
  'RELEASED': 'آزادشده',
  'CLAIMED': 'ضبط‌شده',
};

class GuaranteeEntry {
  const GuaranteeEntry({
    required this.id,
    required this.typeCode,
    required this.number,
    required this.issuer,
    required this.amountRial,
    required this.issueDate,
    required this.expiryDate,
    required this.basisRef,
    required this.status,
    required this.statusNote,
  });
  final int id;
  final String typeCode;
  final String number;
  final String issuer;
  final int amountRial;
  final String issueDate;
  final String expiryDate;
  final String basisRef;
  final String status;
  final String statusNote;

  bool get active => status == 'ACTIVE';
  String get typeLabel => guaranteeTypeLabel(typeCode);
  String get statusLabel => guaranteeStatusLabels[status] ?? status;

  DateTime? get expiry => DateTime.tryParse(expiryDate);

  bool isExpired(DateTime now) {
    final day = DateTime(now.year, now.month, now.day);
    final end = expiry;
    return active && end != null && end.isBefore(day);
  }

  /// Informational reminder; it is not a legal release deadline.
  bool expiresWithin(DateTime now, {int days = 30}) {
    final day = DateTime(now.year, now.month, now.day);
    final end = expiry;
    if (!active || end == null) return false;
    final difference = end.difference(day).inDays;
    return difference >= 0 && difference <= days;
  }
}

class GuaranteeSummary {
  GuaranteeSummary({required this.entries});

  final List<GuaranteeEntry> entries;

  int get activeAmountRial => _sum(
      entries.where((entry) => entry.active).map((entry) => entry.amountRial));

  int get activeCount => entries.where((entry) => entry.active).length;
  bool get isEmpty => entries.isEmpty;

  int expiringCount(DateTime now, {int days = 30}) =>
      entries.where((entry) => entry.expiresWithin(now, days: days)).length;

  int expiredCount(DateTime now) =>
      entries.where((entry) => entry.isExpired(now)).length;

  static int _sum(Iterable<int> values) {
    var total = BigInt.zero;
    for (final value in values) {
      total += BigInt.from(value);
    }
    if (total < BigInt.zero || total > BigInt.from(maxGuaranteeRial)) {
      throw ArgumentError('جمع مبالغ ضمانت‌نامه خارج از محدوده مجاز است.');
    }
    return total.toInt();
  }
}

void validateGuaranteeEntry({
  required String typeCode,
  required String number,
  required String issuer,
  required int amountRial,
  required String issueDate,
  required String expiryDate,
  required String basisRef,
}) {
  if (!guaranteeTypes.any((type) => type.code == typeCode)) {
    throw ArgumentError('نوع ضمانت‌نامه معتبر نیست.');
  }
  if (number.trim().length < 2 || number.trim().length > 80) {
    throw ArgumentError('شماره ضمانت‌نامه باید ۲ تا ۸۰ نویسه باشد.');
  }
  if (issuer.trim().length < 2 || issuer.trim().length > 120) {
    throw ArgumentError('نام صادرکننده ضمانت‌نامه الزامی است.');
  }
  if (amountRial <= 0 || amountRial > maxGuaranteeRial) {
    throw ArgumentError('مبلغ ضمانت‌نامه معتبر نیست.');
  }
  final issue = issueDate.trim();
  final expiry = expiryDate.trim();
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(issue) ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(expiry) ||
      DateTime.tryParse(issue) == null ||
      DateTime.tryParse(expiry) == null) {
    throw ArgumentError('تاریخ صدور یا سررسید ضمانت‌نامه معتبر نیست.');
  }
  if (expiry.compareTo(issue) < 0) {
    throw ArgumentError('سررسید ضمانت‌نامه نمی‌تواند قبل از صدور باشد.');
  }
  if (basisRef.trim().length < 3 || basisRef.trim().length > 160) {
    throw ArgumentError('مرجع مستند ضمانت‌نامه الزامی است.');
  }
}

void validateGuaranteeStatusChange(String status, String note) {
  if (status != 'RELEASED' && status != 'CLAIMED') {
    throw ArgumentError('وضعیت جدید ضمانت‌نامه معتبر نیست.');
  }
  if (note.trim().length < 5 || note.trim().length > 300) {
    throw ArgumentError('دلیل آزادسازی یا ضبط باید ۵ تا ۳۰۰ نویسه باشد.');
  }
}
