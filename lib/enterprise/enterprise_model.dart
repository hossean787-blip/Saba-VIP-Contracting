/// Domain rules for tenders, CRM, risk, legal cases, fleet, FX and approvals.
/// Money is integer RIAL, work hours use integer milli-hours, foreign amounts
/// use integer minor units.

enum TenderStatus {
  draft('DRAFT', 'پیش‌نویس'),
  submitted('SUBMITTED', 'ارسال‌شده'),
  won('WON', 'برنده'),
  lost('LOST', 'بازنده'),
  cancelled('CANCELLED', 'لغوشده');

  const TenderStatus(this.code, this.title);
  final String code, title;
  static TenderStatus? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum CrmChannel {
  call('CALL', 'تماس'),
  meeting('MEETING', 'جلسه'),
  email('EMAIL', 'ایمیل'),
  complaint('COMPLAINT', 'شکایت'),
  other('OTHER', 'سایر');

  const CrmChannel(this.code, this.title);
  final String code, title;
  static CrmChannel? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum OpportunityStage {
  lead('LEAD', 'سرنخ'),
  qualified('QUALIFIED', 'واجد شرایط'),
  proposal('PROPOSAL', 'پیشنهاد قیمت'),
  won('WON', 'برنده'),
  lost('LOST', 'ازدست‌رفته');

  const OpportunityStage(this.code, this.title);
  final String code, title;
  static OpportunityStage? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum RiskCategory {
  financial('FINANCIAL', 'مالی'),
  execution('EXECUTION', 'اجرایی'),
  legal('LEGAL', 'حقوقی'),
  time('TIME', 'زمانی'),
  hse('HSE', 'ایمنی و HSE'),
  other('OTHER', 'سایر');

  const RiskCategory(this.code, this.title);
  final String code, title;
  static RiskCategory? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum RiskStatus {
  open('OPEN', 'باز'),
  mitigated('MITIGATED', 'کاهش‌یافته'),
  closed('CLOSED', 'بسته'),
  occurred('OCCURRED', 'رخ‌داده');

  const RiskStatus(this.code, this.title);
  final String code, title;
  static RiskStatus? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum LegalKind {
  claim('CLAIM', 'ادعای مالی/زمانی'),
  dispute('DISPUTE', 'اختلاف قراردادی'),
  arbitration('ARBITRATION', 'داوری'),
  court('COURT', 'پرونده قضایی'),
  notice('NOTICE', 'اخطار/اظهارنامه');

  const LegalKind(this.code, this.title);
  final String code, title;
  static LegalKind? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum LegalStatus {
  open('OPEN', 'باز'),
  inProgress('IN_PROGRESS', 'در جریان'),
  settled('SETTLED', 'تسویه‌شده'),
  closed('CLOSED', 'بسته');

  const LegalStatus(this.code, this.title);
  final String code, title;
  static LegalStatus? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum FleetKind {
  vehicle('VEHICLE', 'خودرو'),
  machine('MACHINE', 'ماشین‌آلات'),
  equipment('EQUIPMENT', 'تجهیزات');

  const FleetKind(this.code, this.title);
  final String code, title;
  static FleetKind? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum FleetOwnership {
  owned('OWNED', 'ملکی'),
  rented('RENTED', 'استیجاری');

  const FleetOwnership(this.code, this.title);
  final String code, title;
  static FleetOwnership? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum ApprovalEntity {
  contract('contract', 'قرارداد'),
  expense('expense', 'هزینه'),
  statement('statement', 'صورت‌وضعیت'),
  tender('tender', 'مناقصه');

  const ApprovalEntity(this.code, this.title);
  final String code, title;
  static ApprovalEntity? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

enum ApprovalStatus {
  pending('PENDING', 'در انتظار'),
  approved('APPROVED', 'تأییدشده'),
  rejected('REJECTED', 'ردشده');

  const ApprovalStatus(this.code, this.title);
  final String code, title;
  static ApprovalStatus? byCode(String code) =>
      values.where((item) => item.code == code).firstOrNull;
}

bool _isoDate(String value) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim());

int tenderProfitRial({required int bidRial, required int estimatedCostRial}) =>
    bidRial - estimatedCostRial;

/// Margin in basis points of the bid price (1 bp = 0.01%).
int tenderMarginBp({required int bidRial, required int estimatedCostRial}) {
  if (bidRial <= 0) throw ArgumentError('مبلغ پیشنهاد باید مثبت باشد.');
  return (tenderProfitRial(
              bidRial: bidRial, estimatedCostRial: estimatedCostRial) *
          10000) ~/
      bidRial;
}

String? validateTender({
  required String tenderNo,
  required String title,
  required String clientName,
  required String deadline,
  required int estimatedCostRial,
  required int bidPriceRial,
  required int guaranteeRial,
  required String? guaranteeExpiry,
  required int riskScore,
}) {
  if (tenderNo.trim().isEmpty || tenderNo.trim().length > 60) {
    return 'شماره مناقصه الزامی و حداکثر ۶۰ نویسه است.';
  }
  if (title.trim().length < 2 || clientName.trim().length < 2) {
    return 'عنوان مناقصه و نام کارفرما الزامی است.';
  }
  if (!_isoDate(deadline)) return 'مهلت ارسال پیشنهاد معتبر نیست.';
  if (estimatedCostRial <= 0 || bidPriceRial <= 0) {
    return 'برآورد هزینه و قیمت پیشنهادی باید مثبت باشند.';
  }
  if (bidPriceRial < estimatedCostRial ~/ 2) {
    return 'قیمت پیشنهادی کمتر از نصف برآورد است؛ حاشیه زیان غیرعادی.';
  }
  if (guaranteeRial < 0) return 'مبلغ ضمانت‌نامه معتبر نیست.';
  if (guaranteeRial > 0 && (guaranteeExpiry == null ||
      !_isoDate(guaranteeExpiry) ||
      guaranteeExpiry.compareTo(deadline) < 0)) {
    return 'برای ضمانت‌نامه، سررسید معتبر پس از مهلت مناقصه لازم است.';
  }
  if (riskScore < 0 || riskScore > 100) return 'امتیاز ریسک بین ۰ تا ۱۰۰ است.';
  return null;
}

int riskScoreOf({required int probability, required int impact}) {
  if (probability < 1 || probability > 5 || impact < 1 || impact > 5) {
    throw ArgumentError('احتمال و شدت اثر باید بین ۱ تا ۵ باشند.');
  }
  return probability * impact;
}

String riskLevelTitle(int score) => score >= 15
    ? 'بحرانی'
    : score >= 8
        ? 'بالا'
        : score >= 4
            ? 'متوسط'
            : 'پایین';

String? validateRisk({
  required String title,
  required int probability,
  required int impact,
  required int actualCostRial,
  required int actualDelayDays,
}) {
  if (title.trim().length < 2) return 'عنوان ریسک الزامی است.';
  if (probability < 1 || probability > 5 || impact < 1 || impact > 5) {
    return 'احتمال و شدت اثر باید بین ۱ تا ۵ باشند.';
  }
  if (actualCostRial < 0 || actualDelayDays < 0) {
    return 'اثر واقعی ریسک معتبر نیست.';
  }
  return null;
}

/// Foreign amount is stored in minor units (e.g. cents) to avoid fractions.
int fxValueRial({
  required int foreignMinor,
  required int rateRial,
  required int decimals,
}) {
  if (foreignMinor <= 0 || rateRial <= 0 || decimals < 0 || decimals > 4) {
    throw ArgumentError('مبلغ ارزی یا نرخ تسعیر معتبر نیست.');
  }
  final scale = _pow10(decimals);
  return (foreignMinor * rateRial + scale ~/ 2) ~/ scale;
}

int _pow10(int power) {
  var value = 1;
  for (var i = 0; i < power; i++) {
    value *= 10;
  }
  return value;
}

/// Positive means a currency gain, negative a loss.
int fxGainLossRial({
  required int foreignMinor,
  required int bookingRateRial,
  required int currentRateRial,
  required int decimals,
}) =>
    fxValueRial(
            foreignMinor: foreignMinor,
            rateRial: currentRateRial,
            decimals: decimals) -
        fxValueRial(
            foreignMinor: foreignMinor,
            rateRial: bookingRateRial,
            decimals: decimals);

/// Cost of one fleet usage in RIAL: hourly rate plus fuel.
int fleetUsageCostRial({
  required int hoursMilli,
  required int hourlyCostRial,
  required int fuelCostRial,
}) {
  if (hoursMilli <= 0 || hourlyCostRial < 0 || fuelCostRial < 0) {
    throw ArgumentError('ساعت کارکرد یا هزینه ناوگان معتبر نیست.');
  }
  return (hoursMilli * hourlyCostRial + 500) ~/ 1000 + fuelCostRial;
}

String? validateLegalCase({
  required String title,
  required String counterparty,
  required int amountClaimedRial,
  required int expectedRecoveryRial,
  required String openedOn,
  required String? deadlineOn,
}) {
  if (title.trim().length < 2) return 'عنوان پرونده الزامی است.';
  if (counterparty.trim().length < 2) return 'طرف اختلاف الزامی است.';
  if (amountClaimedRial < 0 || expectedRecoveryRial < 0) {
    return 'مبالغ پرونده معتبر نیستند.';
  }
  if (expectedRecoveryRial > amountClaimedRial) {
    return 'بازپرداخت انتظاری نمی‌تواند از مبلغ ادعا بیشتر باشد.';
  }
  if (!_isoDate(openedOn)) return 'تاریخ شروع پرونده معتبر نیست.';
  if (deadlineOn != null && deadlineOn.isNotEmpty && !_isoDate(deadlineOn)) {
    return 'مهلت قانونی معتبر نیست.';
  }
  if (deadlineOn != null &&
      deadlineOn.isNotEmpty &&
      deadlineOn.compareTo(openedOn) < 0) {
    return 'مهلت قانونی قبل از شروع پرونده است.';
  }
  return null;
}

class ApprovalStepDraft {
  const ApprovalStepDraft({required this.approverName, this.substituteName});
  final String approverName;
  final String? substituteName;
}

String? validateApprovalSteps(List<ApprovalStepDraft> steps) {
  if (steps.isEmpty) return 'حداقل یک مرحله تأیید لازم است.';
  if (steps.length > 10) return 'حداکثر ۱۰ مرحله تأیید مجاز است.';
  for (final step in steps) {
    if (step.approverName.trim().length < 2) {
      return 'نام تأییدکننده هر مرحله الزامی است.';
    }
  }
  return null;
}

/// Simple decision helper used by reports and tests.
bool isTenderDeadlineNear(String deadline, DateTime now, {int days = 7}) {
  final parsed = DateTime.tryParse(deadline);
  if (parsed == null) return false;
  final diff = parsed.difference(DateTime(now.year, now.month, now.day)).inDays;
  return diff >= 0 && diff <= days;
}
