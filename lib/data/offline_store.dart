import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_sqlcipher/sqflite.dart' as cipher;
import '../reports/report_model.dart';
import '../finance/finance_kind.dart';
import '../finance/expense_catalog.dart';
import '../finance/expense_payment.dart';
import '../finance/receipt_catalog.dart';
import 'receipt_migration.dart';
import 'expense_migration.dart';
import 'receivables_migration.dart';
import 'boq_migration.dart';
import 'deduction_migration.dart';
import 'adjustment_migration.dart';
import 'variation_migration.dart';
import 'guarantee_migration.dart';
import 'attachment_migration.dart';
import 'accounting_migration.dart';
import 'payment_migration.dart';
import 'inventory_migration.dart';
import 'enterprise_migration.dart';
import 'budget_migration.dart';
import 'portal_field_migration.dart';
import 'contracting_v15_migration.dart';
import 'contracting_v16_migration.dart';
import 'contracting_v17_migration.dart';
import 'module_records_migration.dart';
import 'operator_setting_migration.dart';
import 'backup_history_migration.dart';
import 'gl_posting.dart';
import '../finance/payment_method.dart';
import '../security/database_cipher.dart';

class ContractDraft {
  const ContractDraft({
    required this.number,
    required this.title,
    required this.employer,
    required this.contractor,
    required this.startDate,
    this.endDate,
    required this.amountRial,
    this.location = '',
    this.description = '',
  });
  final String number;
  final String title;
  final String employer;
  final String contractor;
  final String startDate;
  final String? endDate;
  final int amountRial;
  final String location;
  final String description;
}

class OfflineStore {
  OfflineStore._(this.db, this.databasePath, {this.encryptionWarning});
  Database db;
  final String databasePath;
  bool _maintenance = false;
  static const databaseVersion = 20;

  /// Key in `app_settings` holding the real operator name for audit trails.
  static const operatorNameKey = 'operator_name';

  /// v17 keys in shared_preferences whose records moved into SQLite in v18.
  static const legacyModulePreferenceKeys = <String>[
    'commercial_invoices',
    'commercial_payroll',
    'commercial_assets',
    'hse_incidents_v1',
  ];

  /// Set when the database could not be encrypted on this launch and the app
  /// continued on the unencrypted file so existing data stays available.
  final String? encryptionWarning;

  /// Test-only entry point that opens an existing SQLite file with the same
  /// validated migrations as production, without Android path_provider.
  @visibleForTesting
  static Future<OfflineStore> openAt(String path) async {
    final opened = await _openValidatedDetailed(path);
    await _migrateLegacyModuleRecords(opened.db);
    return OfflineStore._(opened.db, path, encryptionWarning: opened.warning);
  }

  static Future<OfflineStore> open() async {
    final folder = await getDatabasesPath();
    await Directory(folder).create(recursive: true);
    final dbPath = p.join(folder, 'saba_contracting_v1.sqlite');
    if (!await databaseExists(dbPath)) {
      final data = await rootBundle.load('assets/db/seed.sqlite');
      final bytes =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      // Never overwrite an existing user database on application upgrade.
      await File(dbPath).writeAsBytes(bytes, flush: true);
    }
    final opened = await _openValidatedDetailed(dbPath);
    await _migrateLegacyModuleRecords(opened.db);
    return OfflineStore._(opened.db, dbPath, encryptionWarning: opened.warning);
  }

  /// Copies sales/payroll/asset/HSE records that v17 kept as plaintext JSON in
  /// shared_preferences into the encrypted database, then removes the plaintext
  /// copy. Runs in one transaction: on any error nothing is changed or removed
  /// and the next launch tries again; startup is never blocked.
  static Future<void> _migrateLegacyModuleRecords(Database database) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final present =
          legacyModulePreferenceKeys.where(prefs.containsKey).toList();
      if (present.isEmpty) return;
      await database.transaction((txn) async {
        for (final key in present) {
          final raw = prefs.getString(key);
          if (raw == null || raw.trim().isEmpty) continue;
          final list = jsonDecode(raw) as List<dynamic>;
          switch (key) {
            case 'commercial_invoices':
              for (final entry in list) {
                final m = entry as Map<String, dynamic>;
                await txn.insert(
                    'commercial_invoices',
                    <String, Object?>{
                      'id': m['id'] as int,
                      'customer': (m['customer'] ?? '').toString(),
                      'amount_rial': m['amount_rial'] as int,
                      'date': (m['date'] ?? '').toString(),
                      'paid': (m['paid'] == true) ? 1 : 0,
                    },
                    conflictAlgorithm: ConflictAlgorithm.ignore);
              }
            case 'commercial_payroll':
              for (final entry in list) {
                final m = entry as Map<String, dynamic>;
                await txn.insert(
                    'commercial_payroll',
                    <String, Object?>{
                      'id': m['id'] as int,
                      'employee': (m['employee'] ?? '').toString(),
                      'amount_rial': m['amount_rial'] as int,
                      'month': (m['month'] ?? '').toString(),
                      'paid': (m['paid'] == true) ? 1 : 0,
                    },
                    conflictAlgorithm: ConflictAlgorithm.ignore);
              }
            case 'commercial_assets':
              for (final entry in list) {
                final m = entry as Map<String, dynamic>;
                await txn.insert(
                    'commercial_assets',
                    <String, Object?>{
                      'id': m['id'] as int,
                      'name': (m['name'] ?? '').toString(),
                      'cost_rial': m['cost_rial'] as int,
                      'acquired_date': (m['acquired_date'] ?? '').toString(),
                    },
                    conflictAlgorithm: ConflictAlgorithm.ignore);
              }
            case 'hse_incidents_v1':
              for (final entry in list) {
                final m = entry as Map<String, dynamic>;
                await txn.insert(
                    'commercial_hse_incidents',
                    <String, Object?>{
                      'id': m['id'] as int,
                      'date': (m['date'] ?? '').toString(),
                      'type': (m['type'] ?? 'INCIDENT').toString(),
                      'severity': (m['severity'] ?? 'MEDIUM').toString(),
                      'description': (m['description'] ?? '').toString(),
                      'location': (m['location'] ?? '').toString(),
                    },
                    conflictAlgorithm: ConflictAlgorithm.ignore);
              }
          }
        }
      });
      // Only after the encrypted database holds every record, drop plaintext.
      for (final key in present) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Existing preference data stays untouched for the next attempt.
    }
  }

  /// Name of the person using this install, stored in the encrypted database.
  Future<String?> operatorName() async {
    final rows = await db.query('app_settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: const [operatorNameKey],
        limit: 1);
    if (rows.isEmpty) return null;
    final value = (rows.first['value'] as String? ?? '').trim();
    return value.isEmpty ? null : value;
  }

  /// Saves the operator name; an empty value clears it.
  Future<void> setOperatorName(String name) async {
    final value = name.trim();
    if (value.length > 120) {
      throw ArgumentError('نام کاربر نباید بیشتر از ۱۲۰ نویسه باشد.');
    }
    if (value.isEmpty) {
      await db.delete('app_settings',
          where: 'key = ?', whereArgs: const [operatorNameKey]);
      return;
    }
    await db.insert(
      'app_settings',
      <String, Object?>{
        'key': operatorNameKey,
        'value': value,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Durable backup/restore events, newest first (table `backup_history`).
  static const maxBackupHistory = 30;

  Future<List<Map<String, dynamic>>> backupHistory() async {
    try {
      final rows = await db.query('backup_history',
          orderBy: 'id DESC', limit: maxBackupHistory);
      return [
        for (final row in rows)
          <String, dynamic>{
            'type': row['kind'],
            'at': row['happened_at'],
            'file': row['file_name'],
            'bytes': row['byte_size'],
            'sha256': row['sha256'],
            'schema_version': row['schema_version'],
            'rollback_kept': row['rollback_kept'] == 1,
          },
      ];
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  /// Records a backup file that was fully written and encrypted on this device.
  Future<void> recordBackup({
    required String fileName,
    required int bytes,
    required String sha256,
  }) async {
    await _addBackupEvent(
      kind: 'BACKUP',
      fileName: fileName,
      bytes: bytes,
      sha256: sha256,
      rollbackKept: false,
    );
  }

  /// Records a successful restore, including the pre-restore safety copy.
  Future<void> recordRestore({
    required String fileName,
    required String sha256,
    bool rollbackKept = true,
  }) async {
    await _addBackupEvent(
      kind: 'RESTORE',
      fileName: fileName,
      bytes: null,
      sha256: sha256,
      rollbackKept: rollbackKept,
    );
  }

  Future<void> _addBackupEvent({
    required String kind,
    required String fileName,
    required int? bytes,
    required String sha256,
    required bool rollbackKept,
  }) async {
    await db.transaction((txn) async {
      await txn.insert('backup_history', <String, Object?>{
        'kind': kind,
        'happened_at': DateTime.now().toUtc().toIso8601String(),
        'file_name': fileName,
        'byte_size': bytes,
        'sha256': sha256,
        'schema_version': databaseVersion,
        'rollback_kept': rollbackKept ? 1 : 0,
      });
      await txn.rawDelete(
        'DELETE FROM backup_history WHERE id NOT IN '
        '(SELECT id FROM backup_history ORDER BY id DESC LIMIT ?)',
        [maxBackupHistory],
      );
    });
  }

  /// Only called from the maintenance screen; no UI writes run concurrently.
  /// Closing the connection checkpoints WAL so the single database file is consistent.
  Future<Uint8List> snapshotDatabase() async {
    if (_maintenance) throw StateError('عملیات نگهداری دیگری در حال اجرا است.');
    _maintenance = true;
    try {
      await db.close();
      try {
        final bytes = await File(databasePath).readAsBytes();
        return Uint8List.fromList(bytes);
      } finally {
        db = await _openValidated(databasePath);
      }
    } finally {
      _maintenance = false;
    }
  }

  static Future<Database> _openRaw(
    String path, {
    String? password,
    int? version,
    OnDatabaseVersionChangeFn? onUpgrade,
    OnDatabaseConfigureFn? onConfigure,
    bool readOnly = false,
    bool singleInstance = true,
  }) {
    if (password != null) {
      return cipher.openDatabase(
        path,
        password: password,
        version: version,
        onUpgrade: onUpgrade,
        onConfigure: onConfigure,
        readOnly: readOnly,
        singleInstance: singleInstance,
      );
    }
    return openDatabase(
      path,
      version: version,
      onUpgrade: onUpgrade,
      onConfigure: onConfigure,
      readOnly: readOnly,
      singleInstance: singleInstance,
    );
  }

  /// Opens a restored or backup candidate for read-only validation. On mobile a
  /// plaintext candidate (older backup or seed) is encrypted first, so the
  /// validated file is exactly the file that will be installed.
  static Future<Database> _openCandidate(String path) async {
    final password = DatabaseCipher.isSupported
        ? await DatabaseCipher.passphraseForOpen()
        : null;
    if (password != null && await DatabaseCipher.isPlaintextFile(path)) {
      try {
        await DatabaseCipher.encryptInPlace(path, password);
      } catch (_) {
        throw StateError(
            'رمزگذاری پایگاه داده پشتیبان ممکن نشد؛ اطلاعات فعلی تغییر نکرد.');
      }
    }
    return _openRaw(path,
        password: password, readOnly: true, singleInstance: false);
  }

  static Future<Database> _openValidated(String path) async =>
      (await _openValidatedDetailed(path)).db;

  /// Opens and validates the live database. On mobile, a plaintext file is
  /// converted to SQLCipher first. If that conversion fails, the untouched
  /// plaintext file is opened instead and a clear warning is returned, so the
  /// user keeps access to all data and the next launch retries the conversion.
  static Future<({Database db, String? warning})> _openValidatedDetailed(
      String path) async {
    var password = DatabaseCipher.isSupported
        ? await DatabaseCipher.passphraseForOpen()
        : null;
    String? warning;
    if (password != null && await DatabaseCipher.isPlaintextFile(path)) {
      // Existing plaintext database (seed or upgrade from an older version)
      // is converted to SQLCipher before it is opened.
      try {
        await DatabaseCipher.encryptInPlace(path, password);
      } catch (_) {
        password = null;
        warning =
            'رمزگذاری پایگاه داده در این اجرا انجام نشد. داده‌های شما تغییر نکرده '
            'و برنامه بدون رمزگذاری ادامه می‌دهد. این کار در اجرای بعدی دوباره '
            'امتحان می‌شود. پیش از بستن برنامه از اطلاعات یک پشتیبان رمزگذاری‌شده '
            'بگیرید.';
      }
    }
    final database = await _openRaw(
      path,
      password: password,
      version: databaseVersion,
      onUpgrade: (db, oldVersion, newVersion) async {
        await upgradeExpenseDatabase(db, oldVersion, newVersion);
        await upgradeReceiptDatabase(db, oldVersion, newVersion);
        await upgradeReceivablesDatabase(db, oldVersion, newVersion);
        await upgradeBoqDatabase(db, oldVersion, newVersion);
        await upgradeDeductionDatabase(db, oldVersion, newVersion);
        await upgradeAdjustmentDatabase(db, oldVersion, newVersion);
        await upgradeVariationDatabase(db, oldVersion, newVersion);
        await upgradeGuaranteeDatabase(db, oldVersion, newVersion);
        await upgradeAttachmentDatabase(db, oldVersion, newVersion);
        await upgradeAccountingDatabase(db, oldVersion, newVersion);
        await upgradePaymentDatabase(db, oldVersion, newVersion);
        await upgradeInventoryDatabase(db, oldVersion, newVersion);
        await upgradeEnterpriseDatabase(db, oldVersion, newVersion);
        await upgradePortalFieldDatabase(db, oldVersion, newVersion);
        await upgradeBudgetDatabase(db, oldVersion, newVersion);
        await upgradeContractingV15Database(db, oldVersion, newVersion);
        await upgradeContractingV16Database(db, oldVersion, newVersion);
        await upgradeContractingV17Database(db, oldVersion, newVersion);
        await upgradeModuleRecordsDatabase(db, oldVersion, newVersion);
        await upgradeOperatorSettingDatabase(db, oldVersion, newVersion);
        await upgradeBackupHistoryDatabase(db, oldVersion, newVersion);
      },
      onConfigure: (d) async => d.execute('PRAGMA foreign_keys=ON'),
    );
    try {
      await _checkDatabase(database);
    } catch (_) {
      await database.close();
      rethrow;
    }
    return (db: database, warning: warning);
  }

  static Future<void> _checkDatabase(Database candidate) async {
    final version = await candidate.rawQuery('PRAGMA user_version');
    final actual = version.first['user_version'] as int?;
    if (actual == null || actual < 1 || actual > databaseVersion) {
      throw StateError('نسخه پایگاه داده ناسازگار است.');
    }
    final check = await candidate.rawQuery('PRAGMA quick_check');
    if (check.first.values.first != 'ok')
      throw StateError('پایگاه داده آسیب دیده است.');
    final foreign = await candidate.rawQuery('PRAGMA foreign_key_check');
    if (foreign.isNotEmpty)
      throw StateError('روابط اطلاعاتی پایگاه داده ناسالم است.');
    final names = await candidate
        .rawQuery("SELECT name FROM sqlite_master WHERE type='table'");
    final tables = names.map((r) => r['name']).toSet();
    if (!tables.containsAll({
      'companies',
      'contracts',
      'parties',
      'activities',
      'expenses',
      'payments',
      'receipts',
      'statements'
    })) {
      throw StateError('ساختار نسخه پشتیبان ناقص است.');
    }
    if (actual >= 2) {
      final columns = await candidate.rawQuery('PRAGMA table_info(expenses)');
      final expenseColumns = columns.map((r) => r['name']).toSet();
      if (!expenseColumns.containsAll(
          {'category_code', 'detail_title', 'counterparty_name'})) {
        throw StateError('ساختار هزینه‌های تفصیلی ناقص است.');
      }
    }
    if (actual >= 3) {
      final columns = await candidate.rawQuery('PRAGMA table_info(receipts)');
      final fields = columns.map((row) => row['name']).toSet();
      if (!fields.containsAll({
        'category_code',
        'detail_title',
        'counterparty_name',
        'reference_no',
        'payment_method',
      })) {
        throw StateError('ساختار تفصیلی دریافت‌های نسخه جدید ناقص است.');
      }
    }
    if (actual >= 4) {
      if (!tables.contains('statement_receipt_audit')) {
        throw StateError('تاریخچه تخصیص دریافت در پایگاه داده موجود نیست.');
      }
    }
    if (actual >= 5) {
      if (!tables.containsAll(
          {'boq_items', 'boq_measurements', 'boq_statement_lines'})) {
        throw StateError('ساختار متره و صورت‌وضعیت ناقص است.');
      }
      final itemColumns =
          await candidate.rawQuery('PRAGMA table_info(boq_items)');
      if (!itemColumns.map((row) => row['name']).toSet().containsAll({
        'contract_id',
        'item_code',
        'unit',
        'planned_quantity_milli',
        'unit_price_rial',
        'coefficient_bp'
      })) {
        throw StateError('اطلاعات ردیف‌های متره ناقص است.');
      }
    }
    if (actual >= 6) {
      if (!tables.containsAll({
        'statement_deduction_lines',
        'statement_deduction_audit',
      })) {
        throw StateError('ساختار ریز کسورات صورت‌وضعیت ناقص است.');
      }
      final columns = await candidate
          .rawQuery('PRAGMA table_info(statement_deduction_lines)');
      if (!columns
          .map((row) => row['name'])
          .toSet()
          .containsAll({'statement_id', 'kind', 'amount_rial', 'basis_ref'})) {
        throw StateError('فیلدهای ریز کسورات ناقص است.');
      }
    }
    if (actual >= 7) {
      if (!tables.contains('contract_adjustments')) {
        throw StateError('دفتر تعدیل مستند قرارداد در پایگاه داده موجود نیست.');
      }
      final columns =
          await candidate.rawQuery('PRAGMA table_info(contract_adjustments)');
      if (!columns.map((row) => row['name']).toSet().containsAll({
        'contract_id',
        'adjustment_date',
        'title',
        'basis_ref',
        'amount_rial'
      })) {
        throw StateError('فیلدهای تعدیل مستند ناقص است.');
      }
    }
    if (actual >= 8) {
      if (!tables.containsAll({'contract_variations', 'contract_guarantees'})) {
        throw StateError(
            'دفتر تغییرات یا ضمانت‌نامه‌ها در پایگاه داده موجود نیست.');
      }
      final variationColumns =
          await candidate.rawQuery('PRAGMA table_info(contract_variations)');
      if (!variationColumns.map((row) => row['name']).toSet().containsAll({
        'contract_id',
        'variation_no',
        'variation_date',
        'title',
        'amount_rial',
        'time_impact_days',
        'status',
        'basis_ref'
      })) {
        throw StateError('فیلدهای دستورکار تغییرات ناقص است.');
      }
      final guaranteeColumns =
          await candidate.rawQuery('PRAGMA table_info(contract_guarantees)');
      if (!guaranteeColumns.map((row) => row['name']).toSet().containsAll({
        'contract_id',
        'kind',
        'guarantee_no',
        'issuer',
        'amount_rial',
        'issue_date',
        'expiry_date',
        'status'
      })) {
        throw StateError('فیلدهای ضمانت‌نامه ناقص است.');
      }
    }
    if (actual >= 9) {
      if (!tables.contains('document_attachments')) {
        throw StateError('جدول پیوست مدارک در پایگاه داده موجود نیست.');
      }
      final columns =
          await candidate.rawQuery('PRAGMA table_info(document_attachments)');
      if (!columns.map((row) => row['name']).toSet().containsAll({
        'company_id',
        'contract_id',
        'entity_type',
        'entity_id',
        'file_name',
        'mime_type',
        'byte_size',
        'sha256',
        'content'
      })) {
        throw StateError('فیلدهای پیوست مدارک ناقص است.');
      }
    }
    if (actual >= 11) {
      final paymentColumns =
          await candidate.rawQuery('PRAGMA table_info(payments)');
      if (!paymentColumns
          .map((row) => row['name'])
          .toSet()
          .contains('payment_method')) {
        throw StateError('فیلد روش پرداخت در پایگاه داده موجود نیست.');
      }
    }
    if (actual >= 14) {
      if (!tables.containsAll({
        'portal_users',
        'portal_user_contracts',
        'portal_sessions',
        'portal_documents',
        'portal_requests',
        'portal_messages',
        'portal_notifications',
        'field_reports',
        'field_report_photos',
        'field_attendance',
        'field_material_requests',
        'field_defects',
        'field_obstacles',
        'field_incidents',
        'field_minutes',
        'field_sync_queue'
      })) {
        throw StateError('ساختار پرتال و کارگاه در پایگاه داده موجود نیست.');
      }
      if (!tables.containsAll({'contract_budgets', 'contract_budget_events'})) {
        throw StateError(
            'ساختار بودجه و کنترل انحراف در پایگاه داده موجود نیست.');
      }
      final budgetColumns =
          await candidate.rawQuery('PRAGMA table_info(contract_budgets)');
      if (!budgetColumns.map((row) => row['name']).toSet().containsAll({
        'company_id',
        'contract_id',
        'category_code',
        'budget_rial',
        'period_start',
        'period_end',
        'status',
        'approved_at'
      })) {
        throw StateError('فیلدهای بودجه پروژه ناقص است.');
      }
    }
    if (actual >= 13) {
      if (!tables.containsAll({
        'tender_opportunities',
        'crm_clients',
        'risk_register',
        'legal_cases',
        'fleet_assets',
        'fleet_usages',
        'fx_rates',
        'contract_currencies',
        'approval_requests',
        'approval_steps',
        'enterprise_documents'
      })) {
        throw StateError('ساختار ماژول‌های سازمانی در پایگاه داده موجود نیست.');
      }
      final stepColumns =
          await candidate.rawQuery('PRAGMA table_info(approval_steps)');
      if (!stepColumns
          .map((row) => row['name'])
          .toSet()
          .containsAll({'request_id', 'step_no', 'approver_name', 'status'})) {
        throw StateError('فیلدهای مراحل تأیید ناقص است.');
      }
    }
    if (actual >= 12) {
      if (!tables.containsAll({
        'warehouses',
        'inventory_items',
        'purchase_orders',
        'purchase_order_lines',
        'stock_movements'
      })) {
        throw StateError('ساختار انبار و خرید در پایگاه داده موجود نیست.');
      }
      final movementColumns =
          await candidate.rawQuery('PRAGMA table_info(stock_movements)');
      if (!movementColumns.map((row) => row['name']).toSet().containsAll({
        'company_id',
        'contract_id',
        'warehouse_id',
        'item_id',
        'direction',
        'quantity_milli',
        'unit_cost_rial'
      })) {
        throw StateError('فیلدهای جابجایی انبار ناقص است.');
      }
      final orderColumns =
          await candidate.rawQuery('PRAGMA table_info(purchase_orders)');
      if (!orderColumns
          .map((row) => row['name'])
          .toSet()
          .containsAll({'order_no', 'status', 'supplier_name', 'expense_id'})) {
        throw StateError('فیلدهای سفارش خرید ناقص است.');
      }
    }
    if (actual >= 10) {
      if (!tables.containsAll(
          {'accounting_accounts', 'journal_entries', 'journal_lines'})) {
        throw StateError('دفتر کل حسابداری در پایگاه داده موجود نیست.');
      }
      final lineColumns =
          await candidate.rawQuery('PRAGMA table_info(journal_lines)');
      if (!lineColumns.map((row) => row['name']).toSet().containsAll(
          {'entry_id', 'account_id', 'debit_rial', 'credit_rial'})) {
        throw StateError('فیلدهای ردیف‌های دفتر روزنامه ناقص است.');
      }
      final entryColumns =
          await candidate.rawQuery('PRAGMA table_info(journal_entries)');
      if (!entryColumns.map((row) => row['name']).toSet().containsAll({
        'company_id',
        'contract_id',
        'entry_no',
        'entry_date',
        'source_type',
        'source_id',
        'status'
      })) {
        throw StateError('فیلدهای دفتر روزنامه ناقص است.');
      }
    }
    if (actual >= 15) {
      if (!tables.containsAll({
        'insurance_profiles',
        'insurance_rates',
        'insurance_personnel',
        'insurance_clearance_requests',
        'insurance_clearance_events',
        'insurance_certificates',
        'contract_closeout_stages',
        'final_statements',
        'final_statement_lines',
        'contract_retentions',
        'retention_releases',
        'employees',
        'payroll_runs',
        'payroll_lines',
        'hse_incidents',
        'purchase_requests',
        'purchase_request_lines'
      })) {
        throw StateError('ساختار بیمه، تسویه و منابع انسانی ناقص است.');
      }
      final rateColumns =
          await candidate.rawQuery('PRAGMA table_info(insurance_rates)');
      if (!rateColumns.map((row) => row['name']).toSet().containsAll({
        'code',
        'rate_bp',
        'base_mode',
        'effective_from',
        'effective_to',
        'source_ref',
        'version'
      })) {
        throw StateError('فیلدهای نرخ بیمه ناقص است.');
      }
    }
    if (actual >= 16) {
      if (!tables.containsAll({
        'customers',
        'sales_invoices',
        'sales_invoice_lines',
        'customer_receipts',
        'sales_returns',
        'asset_categories',
        'fixed_assets',
        'asset_depreciation',
        'asset_transfers',
        'asset_disposals',
        'correspondence',
        'correspondence_routes',
        'fiscal_periods',
        'period_closings',
        'fiscal_opening_balances',
        'inventory_adjustments',
        'sync_outbox',
        'sync_conflicts',
        'sync_state',
        'company_users',
        'app_sessions',
        'audit_log',
        'contract_access_grants'
      })) {
        throw StateError('ساختار نسخه ۱۶ ناقص است.');
      }
      final entryColumns =
          await candidate.rawQuery('PRAGMA table_info(journal_entries)');
      if (!entryColumns.map((row) => row['name']).toSet().containsAll(
          {'idempotency_key', 'reversal_of', 'approved_by', 'approved_at'})) {
        throw StateError('فیلدهای اتمیک دفتر روزنامه ناقص است.');
      }
      final outboxColumns =
          await candidate.rawQuery('PRAGMA table_info(sync_outbox)');
      if (!outboxColumns.map((row) => row['name']).toSet().containsAll({
        'client_key',
        'payload_json',
        'status',
        'attempts',
        'server_revision'
      })) {
        throw StateError('فیلدهای صف همگام‌سازی ناقص است.');
      }
    }
    if (actual >= 17) {
      // Version 17 must allow a reversal chain while keeping one reversal per
      // entry and at most one active entry per document.
      final indexes =
          await candidate.rawQuery('PRAGMA index_list(journal_entries)');
      if (!indexes
          .map((row) => row['name'])
          .toSet()
          .contains('idx_journal_entries_one_reversal')) {
        throw StateError('ایندکس یکتای سند معکوس در پایگاه داده موجود نیست.');
      }
    }
    if (actual >= 18) {
      if (!tables.containsAll({
        'commercial_invoices',
        'commercial_payroll',
        'commercial_assets',
        'commercial_hse_incidents',
      })) {
        throw StateError('ساختار رکوردهای فروش، حقوق، دارایی و HSE ناقص است.');
      }
    }
    if (actual >= 19 && !tables.contains('app_settings')) {
      throw StateError('جدول تنظیمات امن پایگاه داده موجود نیست.');
    }
    if (actual >= 20 && !tables.contains('backup_history')) {
      throw StateError('جدول تاریخچه پشتیبان‌گیری در پایگاه داده موجود نیست.');
    }
  }

  /// Verify a decrypted candidate before making any changes. Preserve rollback
  /// copy if swap fails. No RESET/CREATE is used on original user data.
  Future<void> restoreDatabase(Uint8List sqlite) async {
    if (_maintenance) throw StateError('عملیات نگهداری دیگری در حال اجرا است.');
    _maintenance = true;
    final pending = File('$databasePath.pending-restore');
    final rollback = File('$databasePath.pre-restore');
    var originalMoved = false;
    var candidateInstalled = false;
    try {
      if (await pending.exists()) await pending.delete();
      await pending.writeAsBytes(sqlite, flush: true);
      final candidate = await _openCandidate(pending.path);
      try {
        await _checkDatabase(candidate);
      } finally {
        await candidate.close();
      }
      if (await rollback.exists()) {
        // Never silently destroy an earlier rollback copy.
        throw StateError(
            'نسخه بازگشت قبلی موجود است؛ قبل از بازیابی دوباره باید مدیریت شود.');
      }
      await db.close();
      try {
        await File(databasePath).rename(rollback.path);
        originalMoved = true;
        await pending.rename(databasePath);
        candidateInstalled = true;
        db = await _openValidated(databasePath);
      } catch (_) {
        if (candidateInstalled && await File(databasePath).exists()) {
          await File(databasePath).delete();
        }
        if (originalMoved) await rollback.rename(databasePath);
        db = await _openValidated(databasePath);
        rethrow;
      }
      // Original is retained as .pre-restore to allow emergency recovery.
    } finally {
      if (await pending.exists()) await pending.delete();
      _maintenance = false;
    }
  }

  /// Test a decrypted encrypted-backup candidate without changing live data.
  /// Uses a dedicated temporary file, validates the SQLite schema and FKs,
  /// then deletes that file even if the verification fails.
  Future<void> verifyBackupDatabase(Uint8List sqlite) async {
    if (_maintenance) throw StateError('عملیات نگهداری در حال اجرا است.');
    if (sqlite.length < 100 ||
        sqlite.length > 256 * 1024 * 1024 ||
        (!DatabaseCipher.isSupported &&
            !DatabaseCipher.looksLikePlaintextSqlite(sqlite))) {
      throw const FormatException('فایل دیتابیس معتبر نیست.');
    }
    _maintenance = true;
    final candidateFile = File('$databasePath.pending-validation');
    try {
      if (await candidateFile.exists()) await candidateFile.delete();
      await candidateFile.writeAsBytes(sqlite, flush: true);
      final validation = await _openCandidate(candidateFile.path);
      try {
        await _checkDatabase(validation);
      } finally {
        await validation.close();
      }
    } finally {
      if (await candidateFile.exists()) await candidateFile.delete();
      _maintenance = false;
    }
  }

  /// The original database is intentionally kept after a successful restore.
  Future<bool> hasEmergencyRollback() =>
      File('$databasePath.pre-restore').exists();

  /// User-confirmed cleanup only; NEVER removes or rewrites active data.
  Future<void> clearEmergencyRollback() async {
    if (_maintenance) throw StateError('عملیات نگهداری در حال اجرا است.');
    _maintenance = true;
    try {
      final rollback = File('$databasePath.pre-restore');
      if (!await rollback.exists()) {
        throw StateError('نسخه بازگشت اضطراری موجود نیست.');
      }
      await rollback.delete();
    } finally {
      _maintenance = false;
    }
  }

  Future<Map<String, Object?>?> company() async {
    final rows = await db.query('companies', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  Future<int> saveCompany(
      {required String name,
      String nationalId = '',
      String registration = '',
      String phone = '',
      String address = ''}) async {
    if (name.trim().isEmpty) throw ArgumentError('نام شرکت الزامی است');
    final current = await company();
    final values = <String, Object?>{
      'name': name.trim(),
      'national_id': nationalId.trim(),
      'registration_no': registration.trim(),
      'phone': phone.trim(),
      'address': address.trim(),
    };
    if (current == null) return db.insert('companies', values);
    final id = current['id'] as int;
    await db.update('companies', values, where: 'id=?', whereArgs: [id]);
    return id;
  }

  Future<int> _findOrCreateParty(
      Transaction txn, int companyId, String name) async {
    final fullName = name.trim();
    if (fullName.isEmpty) throw ArgumentError('نام طرف قرارداد الزامی است');
    final same = await txn.query('parties',
        columns: ['id'],
        where: 'company_id=? AND full_name=?',
        whereArgs: [companyId, fullName],
        limit: 1);
    if (same.isNotEmpty) return same.first['id'] as int;
    return txn.insert('parties',
        {'company_id': companyId, 'full_name': fullName, 'type': 'COMPANY'});
  }

  Future<int> saveContract(int companyId, ContractDraft value,
      {int? editId}) async {
    if (value.number.trim().isEmpty || value.title.trim().isEmpty)
      throw ArgumentError('شماره و عنوان قرارداد الزامی است');
    if (value.amountRial < 0) throw ArgumentError('مبلغ قرارداد معتبر نیست');
    if (value.endDate != null && value.endDate!.compareTo(value.startDate) < 0)
      throw ArgumentError('تاریخ پایان قبل از شروع است');
    return db.transaction((txn) async {
      final employerId =
          await _findOrCreateParty(txn, companyId, value.employer);
      final contractorId =
          await _findOrCreateParty(txn, companyId, value.contractor);
      final data = <String, Object?>{
        'company_id': companyId,
        'contract_no': value.number.trim(),
        'title': value.title.trim(),
        'employer_party_id': employerId,
        'contractor_party_id': contractorId,
        'start_date': value.startDate,
        'end_date': value.endDate,
        'amount_rial': value.amountRial,
        'location': value.location.trim(),
        'scope_of_work': value.description.trim(),
      };
      if (editId == null) return txn.insert('contracts', data);
      final affected = await txn.update('contracts', data,
          where: 'id=? AND company_id=?', whereArgs: [editId, companyId]);
      if (affected != 1) throw StateError('قرارداد موردنظر پیدا نشد');
      return editId;
    });
  }

  Future<List<Map<String, Object?>>> contracts(int companyId,
      {String query = ''}) async {
    final search = query.trim();
    return db.rawQuery('''
      SELECT c.*, e.full_name AS employer_name, k.full_name AS contractor_name,
        f.cost_rial, f.paid_rial, f.received_rial, f.approved_work_rial, f.provisional_margin_rial
      FROM contracts c
      JOIN parties e ON e.id = c.employer_party_id
      JOIN parties k ON k.id = c.contractor_party_id
      JOIN v_contract_financial_summary f ON f.contract_id = c.id
      WHERE c.company_id=? AND (?='' OR c.title LIKE ? OR c.contract_no LIKE ? OR e.full_name LIKE ?)
      ORDER BY c.id DESC
    ''', [companyId, search, '%$search%', '%$search%', '%$search%']);
  }

  Future<Map<String, Object?>?> contract(int id) async {
    final rows = await db.rawQuery('''
      SELECT c.*, e.full_name employer_name, k.full_name contractor_name,
        f.cost_rial, f.paid_rial, f.received_rial, f.approved_work_rial,
        f.approved_net_payable_rial, f.provisional_margin_rial, f.cash_flow_rial
      FROM contracts c
      JOIN parties e ON e.id=c.employer_party_id
      JOIN parties k ON k.id=c.contractor_party_id
      JOIN v_contract_financial_summary f ON f.contract_id=c.id
      WHERE c.id=? LIMIT 1
    ''', [id]);
    return rows.isEmpty ? null : rows.first;
  }

  Future<Map<String, int>> dashboard(int companyId) async {
    final rows = await db.rawQuery('''
      SELECT COUNT(*) AS total,
        COALESCE(SUM(CASE WHEN c.status='ACTIVE' THEN 1 ELSE 0 END),0) AS active,
        COALESCE(SUM(CASE WHEN c.status='ACTIVE' THEN c.amount_rial ELSE 0 END),0) AS contracts_value,
        COALESCE(SUM(f.cost_rial),0) AS costs,
        COALESCE(SUM(f.received_rial),0) AS receipts,
        COALESCE(SUM(f.paid_rial),0) AS payments,
        COALESCE(SUM(f.approved_work_rial),0) AS approved
      FROM contracts c JOIN v_contract_financial_summary f ON f.contract_id=c.id
      WHERE c.company_id=?
    ''', [companyId]);
    return rows.first.map((key, value) => MapEntry(key, (value as int?) ?? 0));
  }

  /// Home dashboard scoped to one contract, not totals for every contract.
  Future<Map<String, int>> dashboardForContract(
      int companyId, int contractId) async {
    final rows = await db.rawQuery('''
      SELECT f.cost_rial AS costs, f.paid_rial AS payments,
        f.received_rial AS receipts, f.approved_work_rial AS approved
      FROM contracts c JOIN v_contract_financial_summary f ON f.contract_id=c.id
      WHERE c.company_id=? AND c.id=? LIMIT 1
    ''', [companyId, contractId]);
    if (rows.isEmpty) throw StateError('قرارداد فعال در این شرکت پیدا نشد.');
    return rows.first.map((key, value) => MapEntry(key, (value as int?) ?? 0));
  }

  Future<int> addActivity(int contractId,
      {required String title,
      required int percent,
      required String date,
      String? note}) {
    if (title.trim().isEmpty || percent < 0 || percent > 100)
      throw ArgumentError('اطلاعات فعالیت نامعتبر است');
    return db.insert('activities', {
      'contract_id': contractId,
      'title': title.trim(),
      'planned_date': date,
      'completed_date': percent == 100 ? date : null,
      'progress_percent': percent,
      'status': percent == 100
          ? 'DONE'
          : percent > 0
              ? 'IN_PROGRESS'
              : 'PLANNED',
      'note': note,
    });
  }

  Future<int> updateActivity(
    int contractId,
    int activityId, {
    required String title,
    required int percent,
    required String date,
    String? note,
  }) async {
    if (title.trim().isEmpty || percent < 0 || percent > 100) {
      throw ArgumentError('اطلاعات فعالیت نامعتبر است');
    }
    final count = await db.update(
        'activities',
        {
          'title': title.trim(),
          'planned_date': date,
          'completed_date': percent == 100 ? date : null,
          'progress_percent': percent,
          'status': percent == 100
              ? 'DONE'
              : percent > 0
                  ? 'IN_PROGRESS'
                  : 'PLANNED',
          'note': note,
        },
        where: 'id=? AND contract_id=?',
        whereArgs: [activityId, contractId]);
    if (count != 1) throw StateError('فعالیت در این قرارداد پیدا نشد.');
    return count;
  }

  /// Delete only an activity owned by the selected contract.
  Future<int> deleteActivity(int contractId, int activityId) async {
    final count = await db.delete('activities',
        where: 'id=? AND contract_id=?', whereArgs: [activityId, contractId]);
    if (count != 1) throw StateError('فعالیت در این قرارداد پیدا نشد.');
    return count;
  }

  Future<List<Map<String, Object?>>> allActivities(int companyId,
      {required int contractId}) async {
    return db.rawQuery('''
      SELECT a.*, c.title AS contract_title, c.contract_no
      FROM activities a JOIN contracts c ON a.contract_id=c.id
      WHERE c.company_id=? AND a.contract_id=?
      ORDER BY CASE a.status WHEN 'IN_PROGRESS' THEN 0 WHEN 'PLANNED' THEN 1 ELSE 2 END,
        a.planned_date DESC, a.id DESC
    ''', [companyId, contractId]);
  }

  /// Company-scoped rows; SQL table/column names come from a closed enum.
  Future<List<Map<String, Object?>>> financialRecords(
      int companyId, FinanceKind kind,
      {required int contractId}) {
    if (kind == FinanceKind.expenses) {
      return db.rawQuery('''
        SELECT t.*, c.title AS contract_title, c.contract_no,
          COALESCE((SELECT SUM(a.amount_rial) FROM expense_payment_allocations a
            WHERE a.expense_id=t.id),0) AS allocated_paid_rial
        FROM expenses t JOIN contracts c ON c.id=t.contract_id
        WHERE c.company_id=? AND t.contract_id=?
        ORDER BY t.expense_date DESC, t.id DESC
      ''', [companyId, contractId]);
    }
    if (kind == FinanceKind.payments) {
      return db.rawQuery('''
        SELECT t.*, c.title AS contract_title, c.contract_no,
          (SELECT GROUP_CONCAT(e.category, '، ')
             FROM expense_payment_allocations a
             JOIN expenses e ON e.id=a.expense_id
             WHERE a.payment_id=t.id) AS allocated_expenses
        FROM payments t JOIN contracts c ON c.id=t.contract_id
        WHERE c.company_id=? AND t.contract_id=?
        ORDER BY t.payment_date DESC, t.id DESC
      ''', [companyId, contractId]);
    }
    return db.rawQuery('''
      SELECT t.*, c.title AS contract_title, c.contract_no
      FROM ${kind.table} AS t JOIN contracts c ON c.id=t.contract_id
      WHERE c.company_id=? AND t.contract_id=?
      ORDER BY t.${kind.dateField} DESC, t.id DESC
    ''', [companyId, contractId]);
  }

  // ---------------------------------------------------------------------------
  // Atomic ledger bridge for the original project documents. Every write and
  // its journal entry commit together; edits and deletes reverse the posted
  // entry and keep the audit trail instead of rewriting history.
  // ---------------------------------------------------------------------------

  static String _today() => DateTime.now().toIso8601String().substring(0, 10);

  Future<int> _companyForContract(DatabaseExecutor txn, int contractId) async {
    final rows = await txn.query('contracts',
        columns: ['company_id'],
        where: 'id=?',
        whereArgs: [contractId],
        limit: 1);
    if (rows.isEmpty) throw StateError('قرارداد پیدا نشد.');
    return rows.single['company_id'] as int;
  }

  Future<Map<String, Object?>?> _activeLegacyEntry(DatabaseExecutor txn,
      int companyId, String sourceType, int sourceId) async {
    final rows = await txn.query('journal_entries',
        columns: ['id', 'entry_date', 'entry_no'],
        where: 'company_id=? AND source_type=? AND source_id=? AND '
            'reversal_of IS NULL AND NOT EXISTS '
            '(SELECT 1 FROM journal_entries r '
            'WHERE r.reversal_of=journal_entries.id)',
        whereArgs: [companyId, sourceType, sourceId],
        limit: 1);
    return rows.isEmpty ? null : rows.single;
  }

  Future<void> _rejectIfClosed(
      DatabaseExecutor txn, int companyId, String date) async {
    final closed = await txn.query('fiscal_periods',
        columns: ['title'],
        where: "company_id=? AND status='CLOSED' "
            'AND ? BETWEEN start_date AND end_date',
        whereArgs: [companyId, date.substring(0, 10)],
        limit: 1);
    if (closed.isNotEmpty) {
      throw StateError(
          'دوره مالی «${closed.single['title']}» بسته است؛ اصلاح آن مجاز نیست.');
    }
  }

  /// Reverse the active journal entry of a document, if any, and return the
  /// reversal entry id. Both the closed-period guard and the reversal run in
  /// the caller's transaction, so a failed edit leaves nothing behind.
  Future<int?> reverseLegacyEntry(
    DatabaseExecutor txn, {
    required int companyId,
    required String sourceType,
    required int sourceId,
    required String reason,
    String? actor,
  }) async {
    final entry =
        await _activeLegacyEntry(txn, companyId, sourceType, sourceId);
    if (entry == null) return null;
    await _rejectIfClosed(txn, companyId, entry['entry_date'].toString());
    return GlPoster.reverse(
      txn,
      companyId: companyId,
      entryId: entry['id'] as int,
      entryDate: _today(),
      reason: reason,
      approvedBy: actor,
    );
  }

  Future<String> _auditFinancial(
    DatabaseExecutor txn, {
    required int companyId,
    required String action,
    required String entityType,
    required int entityId,
    required String reason,
    Map<String, Object?>? before,
    Map<String, Object?>? after,
    String? actor,
    String? requestKey,
    List<int> reversalEntryIds = const [],
    int? newEntryId,
  }) async {
    var effectiveActor = (actor ?? '').trim();
    if (effectiveActor.isEmpty) {
      // Use the real operator name stored in the encrypted database so the
      // audit trail names the person, not a generic «سیستم» entry.
      final rows = await txn.query('app_settings',
          columns: ['value'],
          where: 'key = ?',
          whereArgs: const [operatorNameKey],
          limit: 1);
      if (rows.isNotEmpty) {
        effectiveActor = (rows.first['value'] as String? ?? '').trim();
      }
    }
    final detail = jsonEncode({
      'reason': reason.trim(),
      'actor': effectiveActor.isEmpty ? 'سیستم' : effectiveActor,
      'before': before,
      'after': after,
      if (requestKey != null && requestKey.trim().isNotEmpty)
        'requestKey': requestKey.trim(),
      if (reversalEntryIds.isNotEmpty) 'reversalEntryIds': reversalEntryIds,
      if (newEntryId != null) 'newEntryId': newEntryId,
    });
    await txn.insert('audit_log', {
      'company_id': companyId,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'detail': detail,
    });
    return detail;
  }

  /// A retried user request must not reverse twice. The accepted request key is
  /// stored in the immutable audit trail and checked inside the transaction.
  Future<bool> _alreadyApplied(DatabaseExecutor txn, int companyId,
      String entityType, int entityId, String? requestKey) async {
    final key = requestKey?.trim() ?? '';
    if (key.isEmpty) return false;
    if (!RegExp(r'^[A-Za-z0-9._:-]{3,120}$').hasMatch(key)) {
      throw ArgumentError('شناسه درخواست معتبر نیست.');
    }
    final rows = await txn.query('audit_log',
        columns: ['id'],
        where: 'company_id=? AND entity_type=? AND entity_id=? AND '
            'detail LIKE ?',
        whereArgs: [companyId, entityType, entityId, '%"requestKey":"$key"%'],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<Map<String, Object?>?> _financialRow(
      DatabaseExecutor txn, String table, int contractId, int id) async {
    final rows = await txn.query(table,
        where: 'id=? AND contract_id=?', whereArgs: [id, contractId], limit: 1);
    return rows.isEmpty ? null : rows.single;
  }

  /// Save accrued cost and optional real cash payment atomically.
  Future<int> addExpenseWithPayment(
    int contractId, {
    required int amountRial,
    required String date,
    required ExpenseDetail expenseDetail,
    int paidRial = 0,
    String paymentMethod = 'TRANSFER',
    String? memo,
  }) async {
    if (amountRial <= 0 || paidRial < 0 || paidRial > amountRial) {
      throw ArgumentError('مبلغ هزینه یا پرداخت نامعتبر است');
    }
    final error = expenseDetail.validate();
    if (error != null) throw ArgumentError(error);
    if (paidRial > 0) {
      final methodProblem = validatePaymentMethod(paymentMethod);
      if (methodProblem != null) throw ArgumentError(methodProblem);
    }
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      final expenseId = await txn.insert('expenses', {
        'contract_id': contractId,
        'expense_date': date,
        'category': expenseDetail.categoryTitle,
        'category_code': expenseDetail.categoryCode,
        'detail_title': expenseDetail.detailTitle.trim(),
        'counterparty_name': expenseDetail.counterpartyName.trim(),
        'amount_rial': amountRial,
        'memo': memo?.trim(),
      });
      int? paymentId;
      if (paidRial > 0) {
        paymentId = await txn.insert('payments', {
          'contract_id': contractId,
          'payment_date': date,
          'amount_rial': paidRial,
          'payment_method': paymentMethod,
          'memo': 'پرداخت هنگام ثبت هزینه شماره $expenseId',
        });
        await txn.insert('expense_payment_allocations', {
          'expense_id': expenseId,
          'payment_id': paymentId,
          'amount_rial': paidRial,
        });
      }
      await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'EXPENSE', sourceId: expenseId);
      if (paymentId != null) {
        await GlPoster.postLegacyDocument(txn,
            companyId: companyId, sourceType: 'PAYMENT', sourceId: paymentId);
      }
      return expenseId;
    });
  }

  Future<int> addExpensePayment(
    int contractId,
    int expenseId, {
    required int amountRial,
    required String date,
    String paymentMethod = 'TRANSFER',
    String? memo,
  }) async {
    if (amountRial <= 0) throw ArgumentError('مبلغ پرداخت نامعتبر است');
    final methodProblem = validatePaymentMethod(paymentMethod);
    if (methodProblem != null) throw ArgumentError(methodProblem);
    return db.transaction((txn) async {
      final expenses = await txn.query('expenses',
          columns: ['amount_rial'],
          where: 'id=? AND contract_id=?',
          whereArgs: [expenseId, contractId]);
      if (expenses.isEmpty) throw StateError('هزینه در این قرارداد پیدا نشد');
      final rows = await txn.rawQuery(
          'SELECT COALESCE(SUM(amount_rial),0) AS paid FROM expense_payment_allocations WHERE expense_id=?',
          [expenseId]);
      final remaining = remainingExpenseRial(
          expenses.single['amount_rial'] as int, rows.single['paid'] as int);
      if (amountRial > remaining)
        throw ArgumentError('پرداخت از مانده بیشتر است');
      final paymentId = await txn.insert('payments', {
        'contract_id': contractId,
        'payment_date': date,
        'amount_rial': amountRial,
        'payment_method': paymentMethod,
        'memo': memo?.trim().isNotEmpty == true
            ? memo!.trim()
            : 'پرداخت هزینه شماره $expenseId',
      });
      await txn.insert('expense_payment_allocations', {
        'expense_id': expenseId,
        'payment_id': paymentId,
        'amount_rial': amountRial,
      });
      await GlPoster.postLegacyDocument(txn,
          companyId: await _companyForContract(txn, contractId),
          sourceType: 'PAYMENT',
          sourceId: paymentId);
      return paymentId;
    });
  }

  /// Edit accrued cost without rewriting or losing any real cash payments.
  /// An expense already paid cannot be reduced below the allocated amount.
  Future<int> updateExpense(
    int contractId,
    int expenseId, {
    required int amountRial,
    required String date,
    required ExpenseDetail expenseDetail,
    String? memo,
    String? reason,
    String? actor,
    String? requestKey,
  }) async {
    if (amountRial <= 0) throw ArgumentError('مبلغ هزینه نامعتبر است');
    final error = expenseDetail.validate();
    if (error != null) throw ArgumentError(error);
    final changeReason =
        (reason ?? '').trim().isEmpty ? 'ویرایش سند هزینه' : reason!.trim();
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      if (await _alreadyApplied(
          txn, companyId, 'expenses', expenseId, requestKey)) {
        return 1;
      }
      final before =
          await _financialRow(txn, 'expenses', contractId, expenseId);
      if (before == null) throw StateError('هزینه در این قرارداد پیدا نشد.');
      final rows = await txn.rawQuery(
          'SELECT COALESCE(SUM(amount_rial),0) AS paid FROM expense_payment_allocations WHERE expense_id=?',
          [expenseId]);
      final paid = rows.first['paid'] as int;
      if (amountRial < paid) {
        throw ArgumentError(
            'مبلغ هزینه نمی‌تواند کمتر از پرداخت‌های ثبت‌شده باشد.');
      }
      final reversalId = await reverseLegacyEntry(txn,
          companyId: companyId,
          sourceType: 'EXPENSE',
          sourceId: expenseId,
          reason: changeReason,
          actor: actor);
      final count = await txn.update(
          'expenses',
          {
            'expense_date': date,
            'category': expenseDetail.categoryTitle,
            'category_code': expenseDetail.categoryCode,
            'detail_title': expenseDetail.detailTitle.trim(),
            'counterparty_name': expenseDetail.counterpartyName.trim(),
            'amount_rial': amountRial,
            'memo': memo?.trim(),
          },
          where: 'id=? AND contract_id=?',
          whereArgs: [expenseId, contractId]);
      final newEntryId = await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'EXPENSE', sourceId: expenseId);
      await _auditFinancial(txn,
          companyId: companyId,
          action: 'FINANCIAL_UPDATE',
          entityType: 'expenses',
          entityId: expenseId,
          reason: changeReason,
          before: before,
          after: await _financialRow(txn, 'expenses', contractId, expenseId),
          actor: actor,
          requestKey: requestKey,
          reversalEntryIds: [if (reversalId != null) reversalId],
          newEntryId: newEntryId);
      return count;
    });
  }

  Future<int> updateReceipt(
    int contractId,
    int receiptId, {
    required int amountRial,
    required String date,
    required ReceiptDetail receiptDetail,
    String? memo,
    String? reason,
    String? actor,
    String? requestKey,
  }) async {
    if (amountRial <= 0) throw ArgumentError('مبلغ دریافت نامعتبر است.');
    final problem = receiptDetail.validate();
    if (problem != null) throw ArgumentError(problem);
    final changeReason =
        (reason ?? '').trim().isEmpty ? 'ویرایش سند دریافت' : reason!.trim();
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      if (await _alreadyApplied(
          txn, companyId, 'receipts', receiptId, requestKey)) {
        return 1;
      }
      final before =
          await _financialRow(txn, 'receipts', contractId, receiptId);
      if (before == null) throw StateError('دریافت در این قرارداد پیدا نشد.');
      final reversalId = await reverseLegacyEntry(txn,
          companyId: companyId,
          sourceType: 'RECEIPT',
          sourceId: receiptId,
          reason: changeReason,
          actor: actor);
      final count = await txn.update(
          'receipts',
          {
            'receipt_date': date,
            'amount_rial': amountRial,
            'category_code': receiptDetail.categoryCode,
            'detail_title': receiptDetail.detailTitle.trim(),
            'counterparty_name': receiptDetail.payerName.trim(),
            'payment_method': receiptDetail.paymentMethod,
            'reference_no': receiptDetail.referenceNo.trim(),
            'memo': memo?.trim(),
          },
          where: 'id=? AND contract_id=?',
          whereArgs: [receiptId, contractId]);
      if (count != 1) throw StateError('دریافت در این قرارداد پیدا نشد.');
      final newEntryId = await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'RECEIPT', sourceId: receiptId);
      await _auditFinancial(txn,
          companyId: companyId,
          action: 'FINANCIAL_UPDATE',
          entityType: 'receipts',
          entityId: receiptId,
          reason: changeReason,
          before: before,
          after: await _financialRow(txn, 'receipts', contractId, receiptId),
          actor: actor,
          requestKey: requestKey,
          reversalEntryIds: [if (reversalId != null) reversalId],
          newEntryId: newEntryId);
      return count;
    });
  }

  Future<int> updateStatement(
    int contractId,
    int statementId, {
    required String number,
    required String date,
    required int grossRial,
    required int vatRial,
    required int deductionsRial,
    required String status,
    String description = '',
    String? reason,
    String? actor,
    String? requestKey,
  }) async {
    if (number.trim().isEmpty ||
        grossRial < 0 ||
        vatRial < 0 ||
        deductionsRial < 0 ||
        deductionsRial > grossRial + vatRial ||
        !const {'DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED'}
            .contains(status)) {
      throw ArgumentError('اطلاعات صورت‌وضعیت معتبر نیست.');
    }
    final changeReason = (reason ?? '').trim().isEmpty
        ? 'ویرایش سند صورت‌وضعیت'
        : reason!.trim();
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      if (await _alreadyApplied(
          txn, companyId, 'statements', statementId, requestKey)) {
        return 1;
      }
      final before =
          await _financialRow(txn, 'statements', contractId, statementId);
      if (before == null)
        throw StateError('صورت‌وضعیت در این قرارداد پیدا نشد.');
      final reversalId = await reverseLegacyEntry(txn,
          companyId: companyId,
          sourceType: 'STATEMENT',
          sourceId: statementId,
          reason: changeReason,
          actor: actor);
      final count = await txn.update(
          'statements',
          {
            'statement_no': number.trim(),
            'statement_date': date,
            'gross_rial': grossRial,
            'vat_rial': vatRial,
            'deductions_rial': deductionsRial,
            'status': status,
            'description': description.trim(),
          },
          where: 'id=? AND contract_id=?',
          whereArgs: [statementId, contractId]);
      if (count != 1) throw StateError('صورت‌وضعیت در این قرارداد پیدا نشد.');
      final newEntryId = await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'STATEMENT', sourceId: statementId);
      await _auditFinancial(txn,
          companyId: companyId,
          action: 'FINANCIAL_UPDATE',
          entityType: 'statements',
          entityId: statementId,
          reason: changeReason,
          before: before,
          after:
              await _financialRow(txn, 'statements', contractId, statementId),
          actor: actor,
          requestKey: requestKey,
          reversalEntryIds: [if (reversalId != null) reversalId],
          newEntryId: newEntryId);
      return count;
    });
  }

  /// Remove a document atomically. Never silently erase an unrelated payment.
  /// Deleting an expense also removes ONLY payments exclusively and fully
  /// allocated to it; otherwise the deletion is rejected.
  Future<int> deleteFinancialRecord(
      int contractId, int recordId, FinanceKind kind,
      {String? reason, String? actor, String? requestKey}) async {
    if (kind == FinanceKind.payments) {
      throw ArgumentError('پرداخت مستقل قابل حذف از این بخش نیست.');
    }
    final changeReason =
        (reason ?? '').trim().isEmpty ? 'حذف سند مالی' : reason!.trim();
    final reversalIds = <int>[];
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      if (await _alreadyApplied(
          txn, companyId, kind.table, recordId, requestKey)) {
        return 1;
      }
      final table = kind.table;
      final found = await txn.query(table,
          where: 'id=? AND contract_id=?', whereArgs: [recordId, contractId]);
      if (found.isEmpty) throw StateError('سند در قرارداد فعال پیدا نشد.');
      final before = found.single;
      if (kind == FinanceKind.expenses) {
        final linked = await txn.rawQuery(
            'SELECT payment_id, amount_rial FROM expense_payment_allocations WHERE expense_id=?',
            [recordId]);
        for (final link in linked) {
          final paymentId = link['payment_id'] as int;
          final payment = await txn.query('payments',
              columns: ['amount_rial'],
              where: 'id=? AND contract_id=?',
              whereArgs: [paymentId, contractId]);
          final allocations = await txn.rawQuery(
              'SELECT COUNT(*) AS count, COALESCE(SUM(amount_rial),0) AS total FROM expense_payment_allocations WHERE payment_id=?',
              [paymentId]);
          if (payment.length != 1 ||
              (allocations.single['count'] as int) != 1 ||
              (allocations.single['total'] as int) !=
                  (payment.single['amount_rial'] as int)) {
            throw StateError(
                'پرداخت مشترک یا تخصیص‌نیافته وجود دارد؛ حذف خودکار امن نیست.');
          }
        }
        // History is corrected, never erased: reverse the posted entries first.
        final expenseReversal = await reverseLegacyEntry(txn,
            companyId: companyId,
            sourceType: 'EXPENSE',
            sourceId: recordId,
            reason: changeReason,
            actor: actor);
        if (expenseReversal != null) reversalIds.add(expenseReversal);
        for (final link in linked) {
          final reversal = await reverseLegacyEntry(txn,
              companyId: companyId,
              sourceType: 'PAYMENT',
              sourceId: link['payment_id'] as int,
              reason: changeReason,
              actor: actor);
          if (reversal != null) reversalIds.add(reversal);
        }
        await txn.delete('expense_payment_allocations',
            where: 'expense_id=?', whereArgs: [recordId]);
        for (final link in linked) {
          await txn.delete('payments',
              where: 'id=? AND contract_id=?',
              whereArgs: [link['payment_id'], contractId]);
        }
      } else {
        final relation =
            kind == FinanceKind.receipts ? 'receipt_id' : 'statement_id';
        final linked = await txn.query('statement_receipt_allocations',
            columns: [relation],
            where: relation + '=?',
            whereArgs: [recordId],
            limit: 1);
        if (linked.isNotEmpty) {
          throw StateError(
              'این سند به تسویه دیگری متصل است؛ حذف آن مجاز نیست.');
        }
        // Even reversed allocations must remain auditable. Do not erase cash
        // receipts or statement records with immutable allocation history.
        final history = await txn.query('statement_receipt_audit',
            columns: ['id'],
            where: relation + '=?',
            whereArgs: [recordId],
            limit: 1);
        if (history.isNotEmpty) {
          throw StateError(
              'این سند سابقه تخصیص دارد و برای حفظ ردپای مالی قابل حذف نیست.');
        }
        final reversal = await reverseLegacyEntry(txn,
            companyId: companyId,
            sourceType: kind == FinanceKind.receipts ? 'RECEIPT' : 'STATEMENT',
            sourceId: recordId,
            reason: changeReason,
            actor: actor);
        if (reversal != null) reversalIds.add(reversal);
      }
      await _auditFinancial(txn,
          companyId: companyId,
          action: 'FINANCIAL_DELETE',
          entityType: table,
          entityId: recordId,
          reason: changeReason,
          before: before,
          actor: actor,
          requestKey: requestKey,
          reversalEntryIds: reversalIds);
      // Attachments belong to their document and must not survive as orphans.
      if (kind == FinanceKind.expenses || kind == FinanceKind.statements) {
        await txn.delete('document_attachments',
            where: 'entity_type=? AND entity_id=? AND contract_id=?',
            whereArgs: [kind.table, recordId, contractId]);
      }
      final count = await txn.delete(table,
          where: 'id=? AND contract_id=?', whereArgs: [recordId, contractId]);
      if (count != 1) throw StateError('حذف سند انجام نشد.');
      return count;
    });
  }

  Future<int> addMoney(int contractId,
      {required String kind,
      required int amountRial,
      required String date,
      ExpenseDetail? expenseDetail,
      ReceiptDetail? receiptDetail,
      String? memo}) async {
    if (amountRial <= 0) throw ArgumentError('مبلغ باید بزرگ‌تر از صفر باشد');
    switch (kind) {
      case 'expenses':
        if (expenseDetail == null) {
          throw ArgumentError('انتخاب نوع و تفصیلی هزینه الزامی است');
        }
        return addExpenseWithPayment(contractId,
            amountRial: amountRial,
            date: date,
            expenseDetail: expenseDetail,
            memo: memo);
      case 'receipts':
        final detail = receiptDetail;
        if (detail == null) {
          throw ArgumentError('نوع دریافت و مشخصات پرداخت‌کننده الزامی است');
        }
        final problem = detail.validate();
        if (problem != null) throw ArgumentError(problem);
        return db.transaction((txn) async {
          final companyId = await _companyForContract(txn, contractId);
          final receiptId = await txn.insert('receipts', {
            'contract_id': contractId,
            'receipt_date': date,
            'amount_rial': amountRial,
            'category_code': detail.categoryCode,
            'detail_title': detail.detailTitle.trim(),
            'counterparty_name': detail.payerName.trim(),
            'payment_method': detail.paymentMethod,
            'reference_no': detail.referenceNo.trim(),
            'memo': memo?.trim(),
          });
          await GlPoster.postLegacyDocument(txn,
              companyId: companyId, sourceType: 'RECEIPT', sourceId: receiptId);
          return receiptId;
        });
      default:
        throw ArgumentError('نوع عملیات مالی نامعتبر است');
    }
  }

  Future<int> addStatement(
    int contractId, {
    required String number,
    required String date,
    required int grossRial,
    int vatRial = 0,
    int deductionsRial = 0,
    String status = 'DRAFT',
    String description = '',
  }) {
    if (number.trim().isEmpty ||
        grossRial < 0 ||
        vatRial < 0 ||
        deductionsRial < 0 ||
        deductionsRial > grossRial + vatRial ||
        !const {'DRAFT', 'SUBMITTED', 'APPROVED', 'REJECTED'}
            .contains(status)) {
      throw ArgumentError('شماره، مبالغ یا وضعیت صورت‌وضعیت معتبر نیست');
    }
    return db.transaction((txn) async {
      final companyId = await _companyForContract(txn, contractId);
      final statementId = await txn.insert('statements', {
        'contract_id': contractId,
        'statement_no': number.trim(),
        'statement_date': date,
        'gross_rial': grossRial,
        'vat_rial': vatRial,
        'deductions_rial': deductionsRial,
        'status': status,
        'description': description.trim(),
      });
      await GlPoster.postLegacyDocument(txn,
          companyId: companyId, sourceType: 'STATEMENT', sourceId: statementId);
      return statementId;
    });
  }

  /// One transaction makes overview, charts, and exported records consistent.
  /// A report cannot leak records of another company/contract.
  Future<ContractReport> report(int companyId, int contractId) async {
    return db.transaction((txn) async {
      final contracts = await txn.rawQuery('''
        SELECT c.*, e.full_name employer_name, k.full_name contractor_name,
          f.cost_rial, f.paid_rial, f.received_rial, f.approved_work_rial,
          f.approved_net_payable_rial, f.provisional_margin_rial, f.cash_flow_rial,
          co.name company_name
        FROM contracts c
        JOIN companies co ON co.id=c.company_id
        JOIN parties e ON e.id=c.employer_party_id
        JOIN parties k ON k.id=c.contractor_party_id
        JOIN v_contract_financial_summary f ON f.contract_id=c.id
        WHERE c.id=? AND c.company_id=? LIMIT 1
      ''', [contractId, companyId]);
      if (contracts.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد');
      final c = contracts.first;
      final rows = <ReportRecord>[];
      final activities = await txn
          .query('activities', where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in activities) {
        rows.add(ReportRecord(
            kind: 'activities',
            dateIso:
                (row['completed_date'] ?? row['planned_date'] ?? '').toString(),
            title: (row['title'] ?? '').toString(),
            amountRial: 0,
            status: '${row['progress_percent']}٪',
            note: (row['note'] ?? '').toString()));
      }
      final expenses = await txn.rawQuery(r'''
        SELECT e.*, COALESCE((SELECT SUM(a.amount_rial)
          FROM expense_payment_allocations a WHERE a.expense_id=e.id),0)
          AS allocated_paid_rial
        FROM expenses e WHERE e.contract_id=?
      ''', [contractId]);
      for (final row in expenses) {
        final detail = (row['detail_title'] ?? '').toString().trim();
        final counterparty = (row['counterparty_name'] ?? '').toString().trim();
        final memo = (row['memo'] ?? '').toString().trim();
        final paid = row['allocated_paid_rial'] as int;
        final remaining = remainingExpenseRial(row['amount_rial'] as int, paid);
        rows.add(ReportRecord(
            kind: 'expenses',
            dateIso: row['expense_date'].toString(),
            title: row['category'].toString(),
            amountRial: row['amount_rial'] as int,
            status: remaining == 0
                ? 'تسویه کامل'
                : paid == 0
                    ? 'پرداخت‌نشده'
                    : 'پرداخت جزئی',
            note: [
              'هزینه شماره ${row['id']}',
              'پرداخت‌شده: $paid ریال',
              'مانده: $remaining ریال',
              if (detail.isNotEmpty) 'تفصیلی: $detail',
              if (counterparty.isNotEmpty) 'طرف حساب: $counterparty',
              if (memo.isNotEmpty) memo,
            ].join(' | ')));
      }
      final links = await txn.rawQuery(r'''
        SELECT a.payment_id,a.expense_id,a.amount_rial
        FROM expense_payment_allocations a
        JOIN expenses e ON e.id=a.expense_id
        JOIN payments p ON p.id=a.payment_id
        WHERE e.contract_id=? AND p.contract_id=?
        ORDER BY a.payment_id,a.expense_id
      ''', [contractId, contractId]);
      final paymentLinks = <int, List<String>>{};
      for (final link in links) {
        paymentLinks.putIfAbsent(link['payment_id'] as int, () => []).add(
            'هزینه شماره ${link['expense_id']}: ${link['amount_rial']} ریال');
      }
      final payments = await txn
          .query('payments', where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in payments) {
        rows.add(ReportRecord(
            kind: 'payments',
            dateIso: row['payment_date'].toString(),
            title: 'پرداخت',
            amountRial: row['amount_rial'] as int,
            note: [
              ...(paymentLinks[row['id']] ??
                  ['پرداخت مستقل (بدون تخصیص به هزینه)']),
              if ((row['memo'] ?? '').toString().trim().isNotEmpty)
                row['memo'].toString(),
            ].join(' | ')));
      }
      final receipts = await txn
          .query('receipts', where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in receipts) {
        final category =
            receiptCategoryByCode((row['category_code'] ?? '').toString());
        final payer = (row['counterparty_name'] ?? '').toString().trim();
        final detail = (row['detail_title'] ?? '').toString().trim();
        final reference = (row['reference_no'] ?? '').toString().trim();
        final originalMemo = (row['memo'] ?? '').toString().trim();
        rows.add(ReportRecord(
          kind: 'receipts',
          dateIso: row['receipt_date'].toString(),
          title: category?.name ?? 'دریافت قدیمی (بدون دسته‌بندی)',
          amountRial: row['amount_rial'] as int,
          note: [
            if (payer.isNotEmpty) 'پرداخت‌کننده: $payer',
            if (detail.isNotEmpty) 'تفصیلی: $detail',
            if (reference.isNotEmpty) 'شماره پیگیری: $reference',
            if (originalMemo.isNotEmpty) originalMemo,
          ].join(' | '),
        ));
      }
      final statements = await txn
          .query('statements', where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in statements) {
        final gross = row['gross_rial'] as int;
        final vat = (row['vat_rial'] as int?) ?? 0;
        final deductions = (row['deductions_rial'] as int?) ?? 0;
        final description = (row['description'] ?? '').toString().trim();
        rows.add(ReportRecord(
          kind: 'statements',
          dateIso: row['statement_date'].toString(),
          title: 'صورت‌وضعیت ${row['statement_no']}',
          amountRial: gross,
          status: (row['status'] ?? '').toString(),
          note:
              'ارزش افزوده: $vat ریال | کسورات: $deductions ریال | خالص: ${gross + vat - deductions} ریال'
              '${description.isEmpty ? '' : ' | $description'}',
        ));
      }
      final variations = await txn.query('contract_variations',
          where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in variations) {
        final days = (row['time_impact_days'] as int?) ?? 0;
        final description = (row['description'] ?? '').toString().trim();
        final basis = (row['basis_ref'] ?? '').toString().trim();
        rows.add(ReportRecord(
          kind: 'variations',
          dateIso: row['variation_date'].toString(),
          title: 'دستورکار ${row['variation_no']} — ${row['title']}',
          amountRial: row['amount_rial'] as int,
          status: (row['status'] ?? '').toString(),
          note: [
            'اثر زمانی: $days روز',
            'مرجع: $basis',
            if (description.isNotEmpty) description,
          ].join(' | '),
        ));
      }
      final guarantees = await txn.query('contract_guarantees',
          where: 'contract_id=?', whereArgs: [contractId]);
      for (final row in guarantees) {
        rows.add(ReportRecord(
          kind: 'guarantees',
          dateIso: row['expiry_date'].toString(),
          title: 'ضمانت‌نامه ${row['guarantee_no']} — ${row['kind']}',
          amountRial: row['amount_rial'] as int,
          status: (row['status'] ?? '').toString(),
          note: [
            'صادرکننده: ${row['issuer']}',
            'صدور: ${row['issue_date']}',
            'سررسید: ${row['expiry_date']}',
            'مرجع: ${row['basis_ref']}',
          ].join(' | '),
        ));
      }
      rows.sort((a, b) => b.dateIso.compareTo(a.dateIso));
      return ContractReport(
        companyName: c['company_name'].toString(),
        contractNo: c['contract_no'].toString(),
        contractTitle: c['title'].toString(),
        employer: c['employer_name'].toString(),
        contractor: c['contractor_name'].toString(),
        contractAmountRial: c['amount_rial'] as int,
        costRial: c['cost_rial'] as int,
        paymentRial: c['paid_rial'] as int,
        receiptRial: c['received_rial'] as int,
        approvedGrossRial: c['approved_work_rial'] as int,
        approvedNetRial: c['approved_net_payable_rial'] as int,
        provisionalMarginRial: c['provisional_margin_rial'] as int,
        cashFlowRial: c['cash_flow_rial'] as int,
        records: List.unmodifiable(rows),
      );
    });
  }

  Future<List<Map<String, Object?>>> records(
      int contractId, String kind) async {
    const allowed = {
      'activities',
      'expenses',
      'payments',
      'receipts',
      'statements'
    };
    if (!allowed.contains(kind)) throw ArgumentError('جدول نامعتبر');
    if (kind == 'expenses') {
      return db.rawQuery('''
        SELECT e.*, COALESCE((SELECT SUM(a.amount_rial)
          FROM expense_payment_allocations a WHERE a.expense_id=e.id),0)
          AS allocated_paid_rial
        FROM expenses e WHERE e.contract_id=? ORDER BY e.id DESC
      ''', [contractId]);
    }
    return db.query(kind,
        where: 'contract_id=?', whereArgs: [contractId], orderBy: 'id DESC');
  }
}
