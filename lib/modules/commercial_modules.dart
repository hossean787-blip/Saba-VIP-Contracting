import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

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

class CommercialModuleStore {
  static const _invoiceKey = 'commercial_invoices';
  static const _payrollKey = 'commercial_payroll';
  static const _assetKey = 'commercial_assets';

  Future<List<SalesInvoice>> loadInvoices() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_invoiceKey);
    if (raw == null || raw.isEmpty) return <SalesInvoice>[];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => SalesInvoice.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveInvoices(List<SalesInvoice> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _invoiceKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<List<PayrollRecord>> loadPayroll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_payrollKey);
    if (raw == null || raw.isEmpty) return <PayrollRecord>[];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => PayrollRecord.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> savePayroll(List<PayrollRecord> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _payrollKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }

  Future<List<FixedAsset>> loadAssets() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_assetKey);
    if (raw == null || raw.isEmpty) return <FixedAsset>[];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => FixedAsset.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> saveAssets(List<FixedAsset> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _assetKey, jsonEncode(items.map((e) => e.toJson()).toList()));
  }
}
