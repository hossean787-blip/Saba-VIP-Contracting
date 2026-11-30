/// Settlement method of an outgoing payment. It decides which cash/bank
/// account the general ledger credits; an unknown/null value must never be
/// silently treated as a specific account beyond the documented default.
const paymentMethods = <String, String>{
  'TRANSFER': 'حواله / انتقال بانکی',
  'CASH': 'نقدی',
  'CHECK': 'چک',
  'POS': 'کارت‌خوان',
  'OTHER': 'سایر',
};

String? validatePaymentMethod(String method) =>
    paymentMethods.containsKey(method) ? null : 'روش پرداخت معتبر نیست.';

String paymentMethodTitle(String? method) =>
    paymentMethods[method] ?? 'حواله / انتقال بانکی';
