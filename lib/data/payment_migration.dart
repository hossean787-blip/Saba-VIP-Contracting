import 'package:sqflite/sqflite.dart';

/// v10 -> v11: outgoing payments must declare a valid settlement method.
/// Existing rows stay untouched (NULL keeps the documented bank default).
const paymentV11Sql = <String>[
  r'''CREATE TRIGGER payment_method_insert_guard BEFORE INSERT ON payments
  WHEN NEW.payment_method IS NOT NULL AND NEW.payment_method NOT IN
    ('TRANSFER','CASH','CHECK','POS','OTHER')
  BEGIN SELECT RAISE(ABORT,'unknown payment method'); END''',
  r'''CREATE TRIGGER payment_method_update_guard BEFORE UPDATE OF payment_method ON payments
  WHEN NEW.payment_method IS NOT NULL AND NEW.payment_method NOT IN
    ('TRANSFER','CASH','CHECK','POS','OTHER')
  BEGIN SELECT RAISE(ABORT,'unknown payment method'); END''',
  'CREATE INDEX IF NOT EXISTS idx_expense_payment_alloc_payment ON expense_payment_allocations(payment_id)',
];

Future<void> upgradePaymentDatabase(
    Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 11 && newVersion >= 11) {
    // Very old seeds may predate the nullable column; add it without touching
    // any existing payment row.
    final columns = await db.rawQuery('PRAGMA table_info(payments)');
    if (!columns.any((row) => row['name'] == 'payment_method')) {
      await db.execute('ALTER TABLE payments ADD COLUMN payment_method TEXT');
    }
    for (final sql in paymentV11Sql) {
      await db.execute(sql);
    }
  }
}
