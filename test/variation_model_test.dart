import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/finance/variation_model.dart';

void main() {
  test('draft requires number, title, date, document and bounded impact', () {
    validateVariationDraft(
      number: 'CO-14',
      date: '2026-11-20',
      title: 'خاکبرداری اضافه',
      description: '',
      amountRial: 1500000,
      timeImpactDays: 10,
      basisRef: 'نامه ۱۲/۴۵',
    );
    expect(
        () => validateVariationDraft(
            number: '',
            date: '2026-11-20',
            title: 'خاکبرداری اضافه',
            description: '',
            amountRial: 1,
            timeImpactDays: 0,
            basisRef: 'نامه ۱۲'),
        throwsArgumentError);
    expect(
        () => validateVariationDraft(
            number: 'CO-1',
            date: '1405/08/20',
            title: 'خاکبرداری اضافه',
            description: '',
            amountRial: 1,
            timeImpactDays: 0,
            basisRef: 'نامه ۱۲'),
        throwsArgumentError);
    expect(
        () => validateVariationDraft(
            number: 'CO-1',
            date: '2026-11-20',
            title: 'خاکبرداری اضافه',
            description: '',
            amountRial: 1,
            timeImpactDays: maxVariationDays + 1,
            basisRef: 'نامه ۱۲'),
        throwsArgumentError);
  });

  test('only approved variations affect the approved impact', () {
    final summary = VariationSummary(entries: const [
      VariationEntry(
          id: 1,
          number: 'CO-1',
          date: '2026-11-01',
          title: 'افزایش',
          description: '',
          amountRial: 2000000,
          timeImpactDays: 15,
          status: 'APPROVED',
          basisRef: 'نامه ۱'),
      VariationEntry(
          id: 2,
          number: 'CO-2',
          date: '2026-11-02',
          title: 'کاهش',
          description: '',
          amountRial: -500000,
          timeImpactDays: -5,
          status: 'APPROVED',
          basisRef: 'نامه ۲'),
      VariationEntry(
          id: 3,
          number: 'CO-3',
          date: '2026-11-03',
          title: 'در انتظار',
          description: '',
          amountRial: 9000000,
          timeImpactDays: 90,
          status: 'DRAFT',
          basisRef: 'نامه ۳'),
      VariationEntry(
          id: 4,
          number: 'CO-4',
          date: '2026-11-04',
          title: 'ردشده',
          description: '',
          amountRial: 7000000,
          timeImpactDays: 40,
          status: 'REJECTED',
          basisRef: 'نامه ۴'),
    ]);
    expect(summary.approvedAmountRial, 1500000);
    expect(summary.approvedTimeDays, 10);
    expect(summary.approvedCount, 2);
    expect(summary.draftCount, 1);
    expect(summary.entries.first.statusLabel, 'تأییدشده');
  });

  test('decision is limited to approve or reject', () {
    validateVariationDecision('APPROVED');
    validateVariationDecision('REJECTED');
    expect(() => validateVariationDecision('DRAFT'), throwsArgumentError);
  });
}
