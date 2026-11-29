/// Subcontractor exposure derived from recognized subcontract expenses and the
/// cash payments allocated to them. It is not a separate contract or invoice.
const int maxSubcontractorRial = 9223372036854775807;

class SubcontractorBalance {
  const SubcontractorBalance({
    required this.name,
    required this.expenseCount,
    required this.recognizedRial,
    required this.paidRial,
  });
  final String name;
  final int expenseCount;
  final int recognizedRial;
  final int paidRial;

  int get outstandingRial => recognizedRial - paidRial;

  bool get isValid =>
      expenseCount > 0 &&
      recognizedRial > 0 &&
      recognizedRial <= maxSubcontractorRial &&
      paidRial >= 0 &&
      paidRial <= recognizedRial;
}

class SubcontractorSnapshot {
  SubcontractorSnapshot({required this.items}) {
    for (final item in items) {
      if (!item.isValid) {
        throw ArgumentError('مانده پیمانکار جزء نامعتبر است.');
      }
    }
  }

  final List<SubcontractorBalance> items;

  int get recognizedRial => _sum(items.map((item) => item.recognizedRial));
  int get paidRial => _sum(items.map((item) => item.paidRial));
  int get outstandingRial => _sum(items.map((item) => item.outstandingRial));

  bool get isEmpty => items.isEmpty;

  static int _sum(Iterable<int> values) {
    var total = BigInt.zero;
    for (final value in values) {
      total += BigInt.from(value);
    }
    if (total < BigInt.zero || total > BigInt.from(maxSubcontractorRial)) {
      throw ArgumentError('جمع مبالغ پیمانکاران جزء خارج از محدوده مجاز است.');
    }
    return total.toInt();
  }
}
