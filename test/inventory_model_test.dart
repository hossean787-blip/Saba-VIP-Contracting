import 'package:flutter_test/flutter_test.dart';
import 'package:saba_vip_contracting/inventory/inventory_model.dart';

void main() {
  group('quantity parsing', () {
    test('accepts Persian, Arabic and decimal quantities', () {
      expect(parseQuantityMilli('۱۲'), 12000);
      expect(parseQuantityMilli('١٢'), 12000);
      expect(parseQuantityMilli('12.5'), 12500);
      expect(parseQuantityMilli('۱۲٫۰۲۵'), 12025);
      expect(parseQuantityMilli(' 1,200 '), 1200000);
    });

    test('rejects zero, negative, malformed and over-precise values', () {
      expect(parseQuantityMilli('0'), isNull);
      expect(parseQuantityMilli('-2'), isNull);
      expect(parseQuantityMilli(''), isNull);
      expect(parseQuantityMilli('1.2345'), isNull);
      expect(parseQuantityMilli('abc'), isNull);
    });

    test('formats milli quantities without float drift', () {
      expect(quantityLabel(12000), '12');
      expect(quantityLabel(12500), '12.5');
      expect(quantityLabel(12025), '12.025');
      expect(quantityLabel(1234567), '1٬234.567');
    });
  });

  group('purchase order totals', () {
    test('rounds each line to whole rial', () {
      expect(lineTotalRial(quantityMilli: 1500, unitPriceRial: 3333), 5000);
      expect(lineTotalRial(quantityMilli: 1000, unitPriceRial: 250000), 250000);
      expect(
          purchaseOrderTotal(const [
            PurchaseLineDraft(
                itemId: 1, quantityMilli: 1000, unitPriceRial: 100000),
            PurchaseLineDraft(
                itemId: 2, quantityMilli: 2500, unitPriceRial: 40000),
          ]),
          200000);
    });

    test('validates duplicates and required fields', () {
      const line = PurchaseLineDraft(
          itemId: 1, quantityMilli: 1000, unitPriceRial: 1000);
      expect(
          validatePurchaseOrder(
              orderNo: 'PO-1',
              date: '2026-11-30',
              supplierName: 'تأمین‌کننده',
              categoryCode: 'materials',
              lines: const [line]),
          isNull);
      expect(
          validatePurchaseOrder(
              orderNo: '',
              date: '2026-11-30',
              supplierName: 'تأمین‌کننده',
              categoryCode: 'materials',
              lines: const [line]),
          contains('شماره'));
      expect(
          validatePurchaseOrder(
              orderNo: 'PO-1',
              date: '2026-11-30',
              supplierName: 'تأمین‌کننده',
              categoryCode: 'materials',
              lines: const [line, line]),
          contains('تکرار'));
      expect(
          validatePurchaseOrder(
              orderNo: 'PO-1',
              date: '2026/11/30',
              supplierName: 'تأمین‌کننده',
              categoryCode: 'materials',
              lines: const [line]),
          contains('تاریخ'));
      expect(
          validatePurchaseOrder(
              orderNo: 'PO-1',
              date: '2026-11-30',
              supplierName: 'تأمین‌کننده',
              categoryCode: 'salary',
              lines: const [line]),
          contains('سرفصل'));
    });

    test('rejects non-positive quantity and price', () {
      expect(() => lineTotalRial(quantityMilli: 0, unitPriceRial: 1000),
          throwsArgumentError);
      expect(() => lineTotalRial(quantityMilli: 1000, unitPriceRial: 0),
          throwsArgumentError);
    });
  });
}
