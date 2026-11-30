import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/enterprise/enterprise_model.dart';

void main() {
  test('tender margin and validation', () {
    expect(
        tenderProfitRial(bidRial: 110000000, estimatedCostRial: 100000000),
        10000000);
    expect(
        tenderMarginBp(bidRial: 110000000, estimatedCostRial: 100000000),
        909);
    expect(
        validateTender(
            tenderNo: 'T-1',
            title: 'پروژه',
            clientName: 'شهرداری',
            deadline: '2026-12-10',
            estimatedCostRial: 1000000,
            bidPriceRial: 1200000,
            guaranteeRial: 100000,
            guaranteeExpiry: '2026-12-20',
            riskScore: 40),
        isNull);
    expect(
        validateTender(
            tenderNo: 'T-1',
            title: 'پروژه',
            clientName: 'شهرداری',
            deadline: '2026-12-10',
            estimatedCostRial: 1000000,
            bidPriceRial: 400000,
            guaranteeRial: 0,
            guaranteeExpiry: null,
            riskScore: 0),
        contains('نصف'));
    expect(
        validateTender(
            tenderNo: 'T-1',
            title: 'پروژه',
            clientName: 'شهرداری',
            deadline: '2026-12-10',
            estimatedCostRial: 1000000,
            bidPriceRial: 1200000,
            guaranteeRial: 100000,
            guaranteeExpiry: '2026-12-01',
            riskScore: 0),
        contains('سررسید'));
  });

  test('risk score, level and validation', () {
    expect(riskScoreOf(probability: 4, impact: 5), 20);
    expect(riskLevelTitle(20), 'بحرانی');
    expect(riskLevelTitle(9), 'بالا');
    expect(riskLevelTitle(3), 'پایین');
    expect(() => riskScoreOf(probability: 0, impact: 3), throwsArgumentError);
    expect(
        validateRisk(
            title: 'تأخیر مصالح',
            probability: 4,
            impact: 5,
            actualCostRial: 0,
            actualDelayDays: 0),
        isNull);
  });

  test('foreign currency conversion and revaluation', () {
    // 125,000.00 USD at 500,000 RIAL.
    expect(
        fxValueRial(
            foreignMinor: 12500000, rateRial: 500000, decimals: 2),
        62500000000);
    expect(
        fxGainLossRial(
            foreignMinor: 12500000,
            bookingRateRial: 500000,
            currentRateRial: 600000,
            decimals: 2),
        12500000000);
    expect(
        fxGainLossRial(
            foreignMinor: 12500000,
            bookingRateRial: 600000,
            currentRateRial: 500000,
            decimals: 2),
        -12500000000);
    expect(
        () => fxValueRial(foreignMinor: 0, rateRial: 1, decimals: 2),
        throwsArgumentError);
  });

  test('fleet usage cost is integer rial', () {
    expect(
        fleetUsageCostRial(
            hoursMilli: 7500, hourlyCostRial: 500000, fuelCostRial: 200000),
        3950000);
    expect(
        fleetUsageCostRial(
            hoursMilli: 1000, hourlyCostRial: 3333, fuelCostRial: 0),
        3333);
    expect(
        () => fleetUsageCostRial(
            hoursMilli: 0, hourlyCostRial: 1, fuelCostRial: 0),
        throwsArgumentError);
  });

  test('legal case validation and recovery bound', () {
    expect(
        validateLegalCase(
            title: 'ادعای تأخیر',
            counterparty: 'کارفرما',
            amountClaimedRial: 1000000,
            expectedRecoveryRial: 500000,
            openedOn: '2026-11-01',
            deadlineOn: '2027-01-01'),
        isNull);
    expect(
        validateLegalCase(
            title: 'ادعا',
            counterparty: 'کارفرما',
            amountClaimedRial: 1000000,
            expectedRecoveryRial: 2000000,
            openedOn: '2026-11-01',
            deadlineOn: null),
        contains('بیشتر'));
    expect(
        validateLegalCase(
            title: 'ادعا',
            counterparty: 'کارفرما',
            amountClaimedRial: 1000000,
            expectedRecoveryRial: 0,
            openedOn: '2026-11-01',
            deadlineOn: '2026-10-01'),
        contains('قبل'));
  });

  test('approval chain validation', () {
    expect(
        validateApprovalSteps(const [
          ApprovalStepDraft(approverName: 'مدیر فنی'),
          ApprovalStepDraft(
              approverName: 'مدیر مالی', substituteName: 'جانشین مالی'),
        ]),
        isNull);
    expect(validateApprovalSteps(const []), contains('مرحله'));
    expect(
        validateApprovalSteps(const [ApprovalStepDraft(approverName: '')]),
        contains('نام'));
  });

  test('tender deadline proximity is calendar based', () {
    final now = DateTime(2026, 11, 30);
    expect(isTenderDeadlineNear('2026-12-05', now), isTrue);
    expect(isTenderDeadlineNear('2026-11-29', now), isFalse);
    expect(isTenderDeadlineNear('2027-02-01', now), isFalse);
  });
}
