import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/finance/subcontractor_model.dart';

void main() {
  test('outstanding is recognized minus allocated cash payments', () {
    const balance = SubcontractorBalance(
        name: 'گروه خاک‌برداری',
        expenseCount: 2,
        recognizedRial: 5000000,
        paidRial: 2000000);
    expect(balance.outstandingRial, 3000000);
    expect(balance.isValid, isTrue);
  });

  test('payments above recognized subcontractor cost are rejected', () {
    const invalid = SubcontractorBalance(
        name: 'پیمانکار', expenseCount: 1, recognizedRial: 100, paidRial: 101);
    expect(invalid.isValid, isFalse);
    expect(() => SubcontractorSnapshot(items: const [invalid]),
        throwsArgumentError);
  });

  test('snapshot totals are contract-level integer rial sums', () {
    final snapshot = SubcontractorSnapshot(items: const [
      SubcontractorBalance(
          name: 'الف', expenseCount: 1, recognizedRial: 700, paidRial: 200),
      SubcontractorBalance(
          name: 'ب', expenseCount: 3, recognizedRial: 300, paidRial: 300),
    ]);
    expect(snapshot.recognizedRial, 1000);
    expect(snapshot.paidRial, 500);
    expect(snapshot.outstandingRial, 500);
    expect(snapshot.isEmpty, isFalse);
    expect(SubcontractorSnapshot(items: const []).isEmpty, isTrue);
  });
}
