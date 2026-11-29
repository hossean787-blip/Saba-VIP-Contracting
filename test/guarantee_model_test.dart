import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/finance/guarantee_model.dart';

GuaranteeEntry entry({
  int id = 1,
  String expiry = '2026-12-20',
  String status = 'ACTIVE',
  int amount = 1000000,
}) =>
    GuaranteeEntry(
      id: id,
      typeCode: 'performance',
      number: 'G-100',
      issuer: 'بانک ملت',
      amountRial: amount,
      issueDate: '2026-11-01',
      expiryDate: expiry,
      basisRef: 'بند ۱۲ قرارداد',
      status: status,
      statusNote: '',
    );

void main() {
  test('guarantee needs valid amount, issuer, reference and date order', () {
    validateGuaranteeEntry(
      typeCode: 'advance',
      number: 'G-1',
      issuer: 'بانک صادرات',
      amountRial: 5000000,
      issueDate: '2026-11-01',
      expiryDate: '2027-11-01',
      basisRef: 'نامه ۴۵',
    );
    expect(
        () => validateGuaranteeEntry(
            typeCode: 'advance',
            number: 'G-1',
            issuer: 'بانک صادرات',
            amountRial: 0,
            issueDate: '2026-11-01',
            expiryDate: '2027-11-01',
            basisRef: 'نامه ۴۵'),
        throwsArgumentError);
    expect(
        () => validateGuaranteeEntry(
            typeCode: 'unknown',
            number: 'G-1',
            issuer: 'بانک صادرات',
            amountRial: 1,
            issueDate: '2026-11-01',
            expiryDate: '2027-11-01',
            basisRef: 'نامه ۴۵'),
        throwsArgumentError);
    expect(
        () => validateGuaranteeEntry(
            typeCode: 'advance',
            number: 'G-1',
            issuer: 'بانک صادرات',
            amountRial: 1,
            issueDate: '2026-11-02',
            expiryDate: '2026-11-01',
            basisRef: 'نامه ۴۵'),
        throwsArgumentError);
  });

  test('expiry window only applies to active guarantees', () {
    final now = DateTime(2026, 11, 29);
    final soon = entry(expiry: '2026-12-20');
    expect(soon.expiresWithin(now), isTrue);
    expect(soon.isExpired(now), isFalse);
    final expired = entry(id: 2, expiry: '2026-11-01');
    expect(expired.isExpired(now), isTrue);
    expect(expired.expiresWithin(now), isFalse);
    final released = entry(id: 3, expiry: '2026-11-01', status: 'RELEASED');
    expect(released.isExpired(now), isFalse);
  });

  test('summary counts only active exposure and reminders', () {
    final now = DateTime(2026, 11, 29);
    final summary = GuaranteeSummary(entries: [
      entry(amount: 1000000),
      entry(id: 2, amount: 2000000, expiry: '2026-12-10'),
      entry(id: 3, amount: 3000000, status: 'RELEASED'),
      entry(id: 4, amount: 4000000, expiry: '2026-11-01'),
    ]);
    expect(summary.activeAmountRial, 7000000);
    expect(summary.activeCount, 3);
    expect(summary.expiringCount(now), 2);
    expect(summary.expiredCount(now), 1);
  });

  test('status change requires a documented reason', () {
    validateGuaranteeStatusChange('RELEASED', 'نامه ۱۲۳ آزادسازی');
    expect(() => validateGuaranteeStatusChange('RELEASED', 'کم'),
        throwsArgumentError);
    expect(() => validateGuaranteeStatusChange('ACTIVE', 'دلیل معتبر'),
        throwsArgumentError);
  });
}
