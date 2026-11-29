/// Documented variation orders (دستورکار/تغییرات قرارداد).
///
/// A variation records a documented amount and/or time impact. Only APPROVED
/// variations count toward the approved impact; approving locks the row and a
/// correction must be registered as a new variation.
const int maxVariationRial = 9223372036854775807;
const int maxVariationDays = 3650;

const variationStatusLabels = <String, String>{
  'DRAFT': 'پیش‌نویس',
  'APPROVED': 'تأییدشده',
  'REJECTED': 'ردشده',
};

class VariationEntry {
  const VariationEntry({
    required this.id,
    required this.number,
    required this.date,
    required this.title,
    required this.description,
    required this.amountRial,
    required this.timeImpactDays,
    required this.status,
    required this.basisRef,
  });
  final int id;
  final String number;
  final String date;
  final String title;
  final String description;
  final int amountRial;
  final int timeImpactDays;
  final String status;
  final String basisRef;

  bool get approved => status == 'APPROVED';
  String get statusLabel => variationStatusLabels[status] ?? status;
}

class VariationSummary {
  VariationSummary({required this.entries});

  final List<VariationEntry> entries;

  int get approvedAmountRial => _sum(
      entries.where((entry) => entry.approved).map((entry) => entry.amountRial),
      maxVariationRial);

  int get approvedTimeDays => _sum(
      entries
          .where((entry) => entry.approved)
          .map((entry) => entry.timeImpactDays),
      maxVariationDays * 1000);

  int get approvedCount => entries.where((entry) => entry.approved).length;
  int get draftCount =>
      entries.where((entry) => entry.status == 'DRAFT').length;
  bool get isEmpty => entries.isEmpty;

  static int _sum(Iterable<int> values, int limit) {
    var total = BigInt.zero;
    for (final value in values) {
      total += BigInt.from(value);
    }
    if (total.abs() > BigInt.from(limit)) {
      throw ArgumentError('جمع تغییرات خارج از محدوده مجاز است.');
    }
    return total.toInt();
  }
}

void validateVariationDraft({
  required String number,
  required String date,
  required String title,
  required String description,
  required int amountRial,
  required int timeImpactDays,
  required String basisRef,
}) {
  final normalizedNumber = number.trim();
  final normalizedTitle = title.trim();
  final normalizedBasis = basisRef.trim();
  final normalizedDate = date.trim();
  if (normalizedNumber.length < 1 || normalizedNumber.length > 60) {
    throw ArgumentError('شماره دستورکار باید ۱ تا ۶۰ نویسه باشد.');
  }
  if (normalizedTitle.length < 3 || normalizedTitle.length > 160) {
    throw ArgumentError('عنوان تغییر باید ۳ تا ۱۶۰ نویسه باشد.');
  }
  if (description.trim().length > 500) {
    throw ArgumentError('شرح تغییر نباید از ۵۰۰ نویسه بیشتر باشد.');
  }
  if (normalizedBasis.length < 3 || normalizedBasis.length > 160) {
    throw ArgumentError('مرجع مستند تغییر باید ۳ تا ۱۶۰ نویسه باشد.');
  }
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(normalizedDate) ||
      DateTime.tryParse(normalizedDate) == null) {
    throw ArgumentError('تاریخ دستورکار معتبر نیست.');
  }
  if (amountRial.abs() > maxVariationRial) {
    throw ArgumentError('مبلغ تغییر خارج از محدوده مجاز است.');
  }
  if (timeImpactDays.abs() > maxVariationDays) {
    throw ArgumentError('اثر زمانی تغییر خارج از محدوده مجاز است.');
  }
}

void validateVariationDecision(String status) {
  if (status != 'APPROVED' && status != 'REJECTED') {
    throw ArgumentError('تصمیم تغییر باید تأیید یا رد باشد.');
  }
}
