/// Documented contract price adjustments (تعدیل).
///
/// No official index, coefficient or statutory rate is assumed. Each line is a
/// user-entered amount with a mandatory document reference. A positive amount
/// raises the contract value and a negative amount lowers it; corrections are
/// made by a new documented line, never by rewriting history.
const int maxAdjustmentRial = 9223372036854775807;

class ContractAdjustmentLine {
  const ContractAdjustmentLine({
    required this.id,
    required this.title,
    required this.date,
    required this.basisRef,
    required this.amountRial,
  });
  final int id;
  final String title;
  final String date;
  final String basisRef;
  final int amountRial;
}

class ContractAdjustmentLedger {
  ContractAdjustmentLedger({
    required this.originalAmountRial,
    required this.lines,
  }) {
    if (originalAmountRial < 0 || originalAmountRial > maxAdjustmentRial) {
      throw ArgumentError('مبلغ اصلی قرارداد معتبر نیست.');
    }
  }

  final int originalAmountRial;
  final List<ContractAdjustmentLine> lines;

  int get totalRial =>
      checkedAdjustmentTotal(lines.map((line) => line.amountRial));

  /// The original amount is preserved; the adjusted value is derived, never
  /// written back into the contract row.
  int get adjustedAmountRial => checkedAdjustedAmount(
        originalAmountRial: originalAmountRial,
        adjustmentsRial: totalRial,
      );

  bool get hasAdjustments => lines.isNotEmpty;
}

void validateAdjustmentEntry({
  required String title,
  required String date,
  required String basisRef,
  required int amountRial,
}) {
  final normalizedTitle = title.trim();
  final normalizedBasis = basisRef.trim();
  final normalizedDate = date.trim();
  if (normalizedTitle.length < 3 || normalizedTitle.length > 160) {
    throw ArgumentError('عنوان تعدیل باید ۳ تا ۱۶۰ نویسه باشد.');
  }
  if (normalizedBasis.length < 3 || normalizedBasis.length > 160) {
    throw ArgumentError('مرجع مستند تعدیل باید ۳ تا ۱۶۰ نویسه باشد.');
  }
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(normalizedDate) ||
      DateTime.tryParse(normalizedDate) == null) {
    throw ArgumentError('تاریخ تعدیل معتبر نیست.');
  }
  if (amountRial == 0 || amountRial.abs() > maxAdjustmentRial) {
    throw ArgumentError('مبلغ تعدیل باید غیرصفر و در محدوده مجاز باشد.');
  }
}

int checkedAdjustmentTotal(Iterable<int> amounts) {
  var total = BigInt.zero;
  for (final amount in amounts) {
    if (amount.abs() > maxAdjustmentRial) {
      throw ArgumentError('مبلغ تعدیل از ظرفیت پایگاه داده بیشتر است.');
    }
    total += BigInt.from(amount);
  }
  if (total.abs() > BigInt.from(maxAdjustmentRial)) {
    throw ArgumentError('جمع تعدیل‌ها از ظرفیت پایگاه داده بیشتر است.');
  }
  return total.toInt();
}

/// Adjusted value must remain a valid non-negative money amount.
int checkedAdjustedAmount({
  required int originalAmountRial,
  required int adjustmentsRial,
}) {
  if (originalAmountRial < 0 || originalAmountRial > maxAdjustmentRial) {
    throw ArgumentError('مبلغ اصلی قرارداد معتبر نیست.');
  }
  final adjusted =
      BigInt.from(originalAmountRial) + BigInt.from(adjustmentsRial);
  if (adjusted < BigInt.zero || adjusted > BigInt.from(maxAdjustmentRial)) {
    throw ArgumentError(
        'مبلغ تعدیل‌شده قرارداد نمی‌تواند منفی یا خارج از محدوده مجاز باشد.');
  }
  return adjusted.toInt();
}
