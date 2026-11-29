import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/finance/adjustment_model.dart';

void main() {
  test('every adjustment requires a title, document and valid date', () {
    expect(
        () => validateAdjustmentEntry(
            title: '  ',
            date: '2026-11-01',
            basisRef: 'نامه ۱۲',
            amountRial: 1),
        throwsArgumentError);
    expect(
        () => validateAdjustmentEntry(
            title: 'تعدیل قیمت',
            date: '2026-11-01',
            basisRef: '',
            amountRial: 1),
        throwsArgumentError);
    expect(
        () => validateAdjustmentEntry(
            title: 'تعدیل قیمت',
            date: '1405/08/20',
            basisRef: 'نامه ۱۲',
            amountRial: 1),
        throwsArgumentError);
    expect(
        () => validateAdjustmentEntry(
            title: 'تعدیل قیمت',
            date: '2026-11-01',
            basisRef: 'نامه ۱۲',
            amountRial: 0),
        throwsArgumentError);
  });

  test('accepted entry keeps exact integer rial', () {
    validateAdjustmentEntry(
        title: 'تعدیل قیمت',
        date: '2026-11-01',
        basisRef: 'ابلاغیه ۱۲/۳۴۵',
        amountRial: 1234567);
  });

  test('positive and negative lines derive the adjusted contract value', () {
    final ledger =
        ContractAdjustmentLedger(originalAmountRial: 5000000, lines: [
      const ContractAdjustmentLine(
          id: 1,
          title: 'افزایش ابلاغی',
          date: '2026-11-01',
          basisRef: 'نامه ۱',
          amountRial: 1200000),
      const ContractAdjustmentLine(
          id: 2,
          title: 'کاهش مصوب',
          date: '2026-11-02',
          basisRef: 'نامه ۲',
          amountRial: -200000),
    ]);
    expect(ledger.totalRial, 1000000);
    expect(ledger.adjustedAmountRial, 6000000);
    expect(ledger.hasAdjustments, isTrue);
    expect(ledger.lines.first.amountRial, 1200000);
  });

  test('adjusted value cannot become negative or overflow', () {
    expect(
        () => checkedAdjustedAmount(
            originalAmountRial: 1000, adjustmentsRial: -1001),
        throwsArgumentError);
    expect(() => checkedAdjustmentTotal([maxAdjustmentRial, 1]),
        throwsArgumentError);
    expect(
        () => checkedAdjustedAmount(
            originalAmountRial: maxAdjustmentRial, adjustmentsRial: 1),
        throwsArgumentError);
    expect(
        checkedAdjustedAmount(originalAmountRial: 1000, adjustmentsRial: -1000),
        0);
  });
}
