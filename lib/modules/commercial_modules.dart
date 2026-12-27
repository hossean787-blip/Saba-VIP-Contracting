import 'package:sqflite/sqflite.dart';

class SalesInvoice {
  const SalesInvoice({
    required this.id,
    required this.customer,
    required this.amountRial,
    required this.date,
    this.paid = false,
  });

  final int id;
  final String customer;
  final int amountRial;
  final String date;
  final bool paid;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'customer': customer,
        'amount_rial': amountRial,
        'date': date,
        'paid': paid,
      };

  static SalesInvoice fromJson(Map<String, dynamic> json) => SalesInvoice(
        id: json['id'] as int,
        customer: json['customer'] as String,
        amountRial: json['amount_rial'] as int,
        date: json['date'] as String,
        paid: json['paid'] as bool? ?? false,
      );
}

class PayrollRecord {
  const PayrollRecord({
    required this.id,
    required this.employee,
    required this.amountRial,
    required this.month,
    this.paid = false,
  });

  final int id;
  final String employee;
  final int amountRial;
  final String month;
  final bool paid;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'employee': employee,
        'amount_rial': amountRial,
        'month': month,
        'paid': paid,
      };

  static PayrollRecord fromJson(Map<String, dynamic> json) => PayrollRecord(
        id: json['id'] as int,
        employee: json['employee'] as String,
        amountRial: json['amount_rial'] as int,
        month: json['month'] as String,
        paid: json['paid'] as bool? ?? false,
      );
}

class FixedAsset {
  const FixedAsset({
    required this.id,
    required this.name,
    required this.costRial,
    required this.acquiredDate,
  });

  final int id;
  final String name;
  final int costRial;
  final String acquiredDate;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'cost_rial': costRial,
        'acquired_date': acquiredDate,
      };

  static FixedAsset fromJson(Map<String, dynamic> json) => FixedAsset(
        id: json['id'] as int,
        name: json['name'] as String,
        costRial: json['cost_rial'] as int,
        acquiredDate: json['acquired_date'] as String,
      );
}

/// Stores sales invoices, payroll records and fixed assets in the encrypted
/// application database (v18); v17 kept them as plaintext JSON preferences.
class CommercialModuleStore {
  CommercialModuleStore(this.db);

  final Database db;

  Future<List<SalesInvoice>> loadInvoices() async {
    final rows = await db.query('commercial_invoices', orderBy: 'id ASC');
    return rows
        .map((r) => SalesInvoice(
              id: r['id'] as int,
              customer: r['customer'] as String,
              amountRial: r['amount_rial'] as int,
              date: r['date'] as String,
              paid: (r['paid'] as int) == 1,
            ))
        .toList();
  }

  Future<void> saveInvoices(List<SalesInvoice> items) async {
    await db.transaction((txn) async {
      await txn.delete('commercial_invoices');
      final batch = txn.batch();
      for (final item in items) {
        batch.insert('commercial_invoices', <String, Object?>{
          'id': item.id,
          'customer': item.customer,
          'amount_rial': item.amountRial,
          'date': item.date,
          'paid': item.paid ? 1 : 0,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<PayrollRecord>> loadPayroll() async {
    final rows = await db.query('commercial_payroll', orderBy: 'id ASC');
    return rows
        .map((r) => PayrollRecord(
              id: r['id'] as int,
              employee: r['employee'] as String,
              amountRial: r['amount_rial'] as int,
              month: r['month'] as String,
              paid: (r['paid'] as int) == 1,
            ))
        .toList();
  }

  Future<void> savePayroll(List<PayrollRecord> items) async {
    await db.transaction((txn) async {
      await txn.delete('commercial_payroll');
      final batch = txn.batch();
      for (final item in items) {
        batch.insert('commercial_payroll', <String, Object?>{
          'id': item.id,
          'employee': item.employee,
          'amount_rial': item.amountRial,
          'month': item.month,
          'paid': item.paid ? 1 : 0,
        });
      }
      await batch.commit(noResult: true);
    });
  }

  Future<List<FixedAsset>> loadAssets() async {
    final rows = await db.query('commercial_assets', orderBy: 'id ASC');
    return rows
        .map((r) => FixedAsset(
              id: r['id'] as int,
              name: r['name'] as String,
              costRial: r['cost_rial'] as int,
              acquiredDate: r['acquired_date'] as String,
            ))
        .toList();
  }

  Future<void> saveAssets(List<FixedAsset> items) async {
    await db.transaction((txn) async {
      await txn.delete('commercial_assets');
      final batch = txn.batch();
      for (final item in items) {
        batch.insert('commercial_assets', <String, Object?>{
          'id': item.id,
          'name': item.name,
          'cost_rial': item.costRial,
          'acquired_date': item.acquiredDate,
        });
      }
      await batch.commit(noResult: true);
    });
  }
}
