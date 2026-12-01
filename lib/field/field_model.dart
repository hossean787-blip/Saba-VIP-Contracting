enum FieldSeverity { low, medium, high, critical }

extension FieldSeverityX on FieldSeverity {
  String get code => name.toUpperCase();
  static FieldSeverity byCode(String code) {
    for (final item in FieldSeverity.values) {
      if (item.code == code) return item;
    }
    throw ArgumentError('شدت نامعتبر است.');
  }
}

enum FieldReportStatus { open, resolved, closed }

enum SyncStatus { pending, synced, conflict }

extension SyncStatusX on SyncStatus {
  String get code => name.toUpperCase();
}

String? validateFieldTitle(String value) {
  final trimmed = value.trim();
  if (trimmed.length < 2 || trimmed.length > 250) {
    return 'عنوان باید بین ۲ تا ۲۵۰ نویسه باشد.';
  }
  return null;
}

String? validateIsoDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value.trim())) {
    return 'تاریخ معتبر نیست.';
  }
  return null;
}
