const budgetCategoryAll = 'ALL';

String budgetStatusLabel(String status) => switch (status) {
      'DRAFT' => 'پیش‌نویس',
      'APPROVED' => 'مصوب',
      'CLOSED' => 'بسته‌شده',
      'CANCELLED' => 'لغوشده',
      _ => 'نامشخص',
    };

int budgetVarianceRial({required int budgetRial, required int actualRial}) =>
    budgetRial - actualRial;

double budgetUsageRatio({required int budgetRial, required int actualRial}) {
  if (budgetRial <= 0) throw ArgumentError('بودجه باید مثبت باشد.');
  if (actualRial < 0) throw ArgumentError('هزینه واقعی نمی‌تواند منفی باشد.');
  return actualRial / budgetRial;
}

String? validateBudget({
  required String title,
  required String categoryCode,
  required int budgetRial,
  required String periodStart,
  required String periodEnd,
}) {
  if (title.trim().length < 2 || title.trim().length > 180) {
    return 'عنوان بودجه باید بین ۲ تا ۱۸۰ نویسه باشد.';
  }
  if (categoryCode != budgetCategoryAll &&
      !RegExp(r'^[a-z][a-z0-9_]{1,39}$').hasMatch(categoryCode)) {
    return 'دسته هزینه معتبر نیست.';
  }
  if (budgetRial <= 0) return 'مبلغ بودجه باید بیشتر از صفر باشد.';
  final start = DateTime.tryParse(periodStart);
  final end = DateTime.tryParse(periodEnd);
  if (start == null || end == null || periodStart.length != 10 ||
      periodEnd.length != 10) {
    return 'بازه زمانی معتبر نیست.';
  }
  if (periodStart.compareTo(periodEnd) > 0) {
    return 'تاریخ شروع نباید بعد از تاریخ پایان باشد.';
  }
  return null;
}
