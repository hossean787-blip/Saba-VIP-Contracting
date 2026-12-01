import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:sqflite/sqflite.dart';

import '../field/field_model.dart';
import '../portal/portal_model.dart';
import 'offline_store.dart';

extension PortalFieldStore on OfflineStore {
  // ---------------- Portal accounts ----------------

  Future<int> createPortalUser({
    int? companyId,
    required String username,
    required String password,
    required String displayName,
    String role = 'CLIENT',
  }) async {
    final usernameError = validatePortalUsername(username);
    if (usernameError != null) throw ArgumentError(usernameError);
    final passwordError = validatePortalPassword(password);
    if (passwordError != null) throw ArgumentError(passwordError);
    if (displayName.trim().length < 2) {
      throw ArgumentError('نام نمایشی الزامی است.');
    }
    if (!const {'CLIENT', 'SUBCONTRACTOR', 'ADMIN'}.contains(role)) {
      throw ArgumentError('نقش پرتال نامعتبر است.');
    }
    if (companyId != null) {
      final company = await db.query('companies',
          columns: ['id'], where: 'id=?', whereArgs: [companyId]);
      if (company.isEmpty) throw StateError('شرکت موردنظر پیدا نشد.');
    }
    final salt = await newSalt();
    final hash = await hashPassword(password, salt);
    try {
      return await db.insert('portal_users', {
        'company_id': companyId,
        'username': username.trim(),
        'password_hash': hash,
        'password_salt': salt,
        'display_name': displayName.trim(),
        'role': role,
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw ArgumentError('نام کاربری تکراری است.');
      }
      rethrow;
    }
  }

  Future<List<Map<String, Object?>>> portalUsers({int? companyId}) async {
    if (companyId == null) {
      return db.query('portal_users', orderBy: 'id DESC');
    }
    return db.query('portal_users',
        where: 'company_id=? OR company_id IS NULL',
        whereArgs: [companyId],
        orderBy: 'id DESC');
  }

  Future<String> loginPortalUser(String username, String password) async {
    final rows = await db.query('portal_users',
        where: 'username=? AND status=?',
        whereArgs: [username.trim(), 'ACTIVE']);
    if (rows.isEmpty) throw StateError('کاربر یا رمز عبور نامعتبر است.');
    final row = rows.single;
    final ok = await verifyPassword(
        password, row['password_salt'].toString(), row['password_hash'].toString());
    if (!ok) throw StateError('کاربر یا رمز عبور نامعتبر است.');
    final userId = row['id'] as int;
    final token = newSessionToken();
    final tokenHash = await _sha256Hex(token);
    final expires = DateTime.now().add(const Duration(days: 7)).toIso8601String();
    await db.insert('portal_sessions', {
      'user_id': userId,
      'token_hash': tokenHash,
      'expires_at': expires,
    });
    await db.update('portal_users', {'last_login_at': DateTime.now().toIso8601String()},
        where: 'id=?', whereArgs: [userId]);
    return token;
  }

  Future<int?> portalUserIdForToken(String token) async {
    final tokenHash = await _sha256Hex(token);
    final rows = await db.rawQuery('''
      SELECT user_id FROM portal_sessions
      WHERE token_hash=? AND revoked_at IS NULL
        AND expires_at > datetime('now')
      LIMIT 1
    ''', [tokenHash]);
    if (rows.isEmpty) return null;
    return rows.single['user_id'] as int;
  }

  Future<void> revokePortalSession(String token) async {
    final tokenHash = await _sha256Hex(token);
    await db.update('portal_sessions', {'revoked_at': DateTime.now().toIso8601String()},
        where: 'token_hash=? AND revoked_at IS NULL', whereArgs: [tokenHash]);
  }

  Future<void> grantPortalContract(
    int userId,
    int contractId, {
    String permission = 'VIEW',
  }) async {
    if (!const {'VIEW', 'REQUEST', 'UPLOAD'}.contains(permission)) {
      throw ArgumentError('سطح دسترسی پرتال نامعتبر است.');
    }
    final user = await db.query('portal_users',
        columns: ['company_id'], where: 'id=?', whereArgs: [userId]);
    if (user.isEmpty) throw StateError('کاربر پرتال پیدا نشد.');
    final contract = await db.query('contracts',
        columns: ['company_id'], where: 'id=?', whereArgs: [contractId]);
    if (contract.isEmpty) throw StateError('قرارداد پیدا نشد.');
    final userCompany = user.single['company_id'];
    if (userCompany != null && userCompany != contract.single['company_id']) {
      throw StateError('قرارداد به شرکت کاربر تعلق ندارد.');
    }
    await db.insert(
      'portal_user_contracts',
      {
        'user_id': userId,
        'contract_id': contractId,
        'permission': permission,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<int>> _portalContractIds(int userId,
      {Set<String> permissions = const {}}) async {
    final rows = permissions.isEmpty
        ? await db.query('portal_user_contracts',
            columns: ['contract_id'], where: 'user_id=?', whereArgs: [userId])
        : await db.rawQuery('''
            SELECT contract_id FROM portal_user_contracts
            WHERE user_id=? AND permission IN (${permissions.map((_) => '?').join(',')})
          ''', [userId, ...permissions]);
    return rows.map((row) => row['contract_id'] as int).toList();
  }

  Future<bool> portalCanAccess(int userId, int contractId,
      {String minimumPermission = 'VIEW'}) async {
    final order = const {'VIEW': 0, 'REQUEST': 1, 'UPLOAD': 2};
    final rows = await db.query('portal_user_contracts',
        columns: ['permission'],
        where: 'user_id=? AND contract_id=?',
        whereArgs: [userId, contractId]);
    if (rows.isEmpty) return false;
    return (order[rows.single['permission']] ?? -1) >=
        (order[minimumPermission] ?? 99);
  }

  Future<List<Map<String, Object?>>> portalContracts(int userId) async {
    final ids = await _portalContractIds(userId);
    if (ids.isEmpty) return const [];
    final placeholders = ids.map((_) => '?').join(',');
    return db.rawQuery('''
      SELECT c.*, e.full_name AS employer_name, k.full_name AS contractor_name
      FROM contracts c
      JOIN parties e ON e.id = c.employer_party_id
      JOIN parties k ON k.id = c.contractor_party_id
      WHERE c.id IN ($placeholders)
      ORDER BY c.id DESC
    ''', ids);
  }

  Future<List<Map<String, Object?>>> portalStatements(
      int userId, int contractId) async {
    if (!await portalCanAccess(userId, contractId)) {
      throw StateError('دسترسی به صورت‌وضعیت‌های این قرارداد مجاز نیست.');
    }
    return db.query('statements',
        where: 'contract_id=?', whereArgs: [contractId],
        orderBy: 'id DESC');
  }

  Future<Map<String, Object?>> portalFinancialSummary(
      int userId, int contractId) async {
    if (!await portalCanAccess(userId, contractId)) {
      throw StateError('دسترسی به اطلاعات مالی این قرارداد مجاز نیست.');
    }
    final rows = await db.rawQuery('''
      SELECT f.* FROM v_contract_financial_summary f
      WHERE f.contract_id=? LIMIT 1
    ''', [contractId]);
    if (rows.isEmpty) throw StateError('خلاصه مالی پیدا نشد.');
    return rows.single;
  }

  Future<int> addPortalDocument(
    int userId,
    int contractId, {
    required String fileName,
    required String mimeType,
    required Uint8List content,
  }) async {
    if (!await portalCanAccess(userId, contractId,
        minimumPermission: 'UPLOAD')) {
      throw StateError('بارگذاری مدرک برای این قرارداد مجاز نیست.');
    }
    if (fileName.trim().isEmpty || content.isEmpty || content.length > 10485760) {
      throw ArgumentError('فایل نامعتبر است.');
    }
    final digest = await Sha256().hash(content);
    final sha256 = digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final id = await db.insert('portal_documents', {
      'user_id': userId,
      'contract_id': contractId,
      'file_name': fileName.trim(),
      'mime_type': mimeType.trim(),
      'byte_size': content.length,
      'sha256': sha256,
      'content': content,
    });
    await addPortalNotification(userId, 'DOCUMENT',
        'مدرک بارگذاری شد', 'فایل «${fileName.trim()}» برای قرارداد $contractId ثبت شد.');
    return id;
  }

  Future<List<Map<String, Object?>>> portalDocuments(
      int userId, int contractId) async {
    if (!await portalCanAccess(userId, contractId)) {
      throw StateError('دسترسی به مدارک این قرارداد مجاز نیست.');
    }
    return db.query('portal_documents',
        where: 'user_id=? AND contract_id=?',
        whereArgs: [userId, contractId],
        orderBy: 'id DESC');
  }

  Future<int> addPortalRequest(
    int userId,
    int contractId, {
    required String type,
    required String title,
    String body = '',
    int amountRial = 0,
  }) async {
    if (!await portalCanAccess(userId, contractId,
        minimumPermission: 'REQUEST')) {
      throw StateError('ثبت درخواست برای این قرارداد مجاز نیست.');
    }
    if (!const {'SETTLEMENT', 'DOCUMENT', 'PAYMENT', 'OTHER'}.contains(type)) {
      throw ArgumentError('نوع درخواست نامعتبر است.');
    }
    if (title.trim().length < 2) throw ArgumentError('عنوان درخواست الزامی است.');
    if (amountRial < 0) throw ArgumentError('مبلغ درخواست نامعتبر است.');
    final id = await db.insert('portal_requests', {
      'user_id': userId,
      'contract_id': contractId,
      'request_type': type,
      'title': title.trim(),
      'body': body.trim().isEmpty ? null : body.trim(),
      'amount_rial': amountRial,
    });
    await addPortalNotification(userId, 'REQUEST', 'درخواست ثبت شد',
        'درخواست «${title.trim()}» در وضعیت بررسی قرار گرفت.');
    return id;
  }

  Future<List<Map<String, Object?>>> portalRequests(int userId,
      {int? contractId}) async {
    if (contractId != null) {
      if (!await portalCanAccess(userId, contractId)) {
        throw StateError('دسترسی به درخواست‌های این قرارداد مجاز نیست.');
      }
      return db.query('portal_requests',
          where: 'user_id=? AND contract_id=?',
          whereArgs: [userId, contractId],
          orderBy: 'id DESC');
    }
    final ids = await _portalContractIds(userId);
    if (ids.isEmpty) return const [];
    final placeholders = ids.map((_) => '?').join(',');
    return db.rawQuery(
        'SELECT * FROM portal_requests WHERE user_id=? AND contract_id IN ($placeholders) ORDER BY id DESC',
        [userId, ...ids]);
  }

  Future<void> updatePortalRequestStatus(
    int requestId, {
    required String status,
    String? decisionNote,
  }) async {
    if (!const {'OPEN', 'IN_REVIEW', 'APPROVED', 'REJECTED', 'CLOSED'}
        .contains(status)) {
      throw ArgumentError('وضعیت درخواست نامعتبر است.');
    }
    final count = await db.update(
      'portal_requests',
      {
        'status': status,
        'decided_at': DateTime.now().toIso8601String(),
        'decision_note': decisionNote?.trim(),
      },
      where: 'id=?',
      whereArgs: [requestId],
    );
    if (count != 1) throw StateError('درخواست پیدا نشد.');
  }

  Future<int> addPortalMessage(
    int userId,
    int contractId, {
    required String senderRole,
    required String body,
  }) async {
    if (!await portalCanAccess(userId, contractId)) {
      throw StateError('ارسال پیام برای این قرارداد مجاز نیست.');
    }
    if (!const {'PORTAL', 'OWNER'}.contains(senderRole)) {
      throw ArgumentError('فرستنده پیام نامعتبر است.');
    }
    if (body.trim().isEmpty) throw ArgumentError('متن پیام الزامی است.');
    return db.insert('portal_messages', {
      'user_id': userId,
      'contract_id': contractId,
      'sender_role': senderRole,
      'body': body.trim(),
    });
  }

  Future<List<Map<String, Object?>>> portalMessages(
      int userId, int contractId) async {
    if (!await portalCanAccess(userId, contractId)) {
      throw StateError('دسترسی به پیام‌های این قرارداد مجاز نیست.');
    }
    return db.query('portal_messages',
        where: 'user_id=? AND contract_id=?',
        whereArgs: [userId, contractId],
        orderBy: 'id ASC');
  }

  Future<int> addPortalNotification(
    int userId,
    String kind,
    String title,
    String? body,
  ) async {
    return db.insert('portal_notifications', {
      'user_id': userId,
      'kind': kind.trim(),
      'title': title.trim(),
      'body': body?.trim(),
    });
  }

  Future<List<Map<String, Object?>>> portalNotifications(int userId,
      {bool unreadOnly = false}) async {
    return db.query('portal_notifications',
        where: unreadOnly ? 'user_id=? AND is_read=0' : 'user_id=?',
        whereArgs: [userId],
        orderBy: 'id DESC');
  }

  Future<void> markPortalNotificationRead(int userId, int notificationId) async {
    final count = await db.update('portal_notifications', {'is_read': 1},
        where: 'id=? AND user_id=?', whereArgs: [notificationId, userId]);
    if (count != 1) throw StateError('اعلان پیدا نشد.');
  }

  // ---------------- Field work ----------------

  Future<int> recordFieldReport(
    int companyId,
    int contractId, {
    required String reportDate,
    String? weather,
    int progressPercent = 0,
    String? notes,
    String? createdBy,
    String? clientReportId,
  }) async {
    if (validateIsoDate(reportDate) != null) {
      throw ArgumentError('تاریخ گزارش معتبر نیست.');
    }
    if (progressPercent < 0 || progressPercent > 100) {
      throw ArgumentError('درصد پیشرفت باید بین ۰ تا ۱۰۰ باشد.');
    }
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final key = (clientReportId == null || clientReportId.trim().isEmpty)
        ? 'local-${DateTime.now().microsecondsSinceEpoch}-${_randomSuffix()}'
        : clientReportId.trim();
    try {
      final id = await db.insert('field_reports', {
        'company_id': companyId,
        'contract_id': contractId,
        'report_date': reportDate.trim(),
        'weather': weather?.trim(),
        'progress_percent': progressPercent,
        'notes': notes?.trim(),
        'created_by': createdBy?.trim(),
        'client_report_id': key,
      });
      await _queueFieldSync('field_report', id, 'CREATE', key,
          '{"contractId":$contractId,"progress":$progressPercent}');
      return id;
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        final existing = await db.query('field_reports',
            columns: ['id'],
            where: 'company_id=? AND client_report_id=?',
            whereArgs: [companyId, key]);
        if (existing.isNotEmpty) return existing.single['id'] as int;
      }
      rethrow;
    }
  }

  Future<int> addFieldReportPhoto(
    int reportId, {
    required String fileName,
    required String mimeType,
    required Uint8List content,
    double? latitude,
    double? longitude,
    String? capturedAt,
  }) async {
    final report = await db.query('field_reports',
        columns: ['id'], where: 'id=?', whereArgs: [reportId]);
    if (report.isEmpty) throw StateError('گزارش کارگاهی پیدا نشد.');
    if (content.isEmpty || content.length > 10485760) {
      throw ArgumentError('تصویر نامعتبر است.');
    }
    final digest = await Sha256().hash(content);
    final sha256 = digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return db.insert('field_report_photos', {
      'report_id': reportId,
      'file_name': fileName.trim(),
      'mime_type': mimeType.trim(),
      'byte_size': content.length,
      'sha256': sha256,
      'content': content,
      'latitude': latitude,
      'longitude': longitude,
      'captured_at': capturedAt?.trim(),
    });
  }

  Future<int> addFieldAttendance(
    int reportId, {
    required String personName,
    String? role,
    required String status,
    int hoursMilli = 0,
  }) async {
    if (!const {'PRESENT', 'ABSENT', 'LATE'}.contains(status)) {
      throw ArgumentError('وضعیت حضور نامعتبر است.');
    }
    if (hoursMilli < 0 || hoursMilli > 24000) {
      throw ArgumentError('ساعات حضور نامعتبر است.');
    }
    final report = await db.query('field_reports',
        columns: ['id'], where: 'id=?', whereArgs: [reportId]);
    if (report.isEmpty) throw StateError('گزارش کارگاهی پیدا نشد.');
    return db.insert('field_attendance', {
      'report_id': reportId,
      'person_name': personName.trim(),
      'role': role?.trim(),
      'status': status,
      'hours_milli': hoursMilli,
    });
  }

  Future<int> requestFieldMaterial(
    int companyId,
    int contractId, {
    required String itemName,
    int quantityMilli = 0,
    String? neededBy,
    String? requestedBy,
    String? clientRequestId,
  }) async {
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    if (itemName.trim().length < 2) throw ArgumentError('نام مصالح الزامی است.');
    if (quantityMilli < 0) throw ArgumentError('مقدار نامعتبر است.');
    if (neededBy != null && validateIsoDate(neededBy) != null) {
      throw ArgumentError('تاریخ نیاز معتبر نیست.');
    }
    final key = (clientRequestId == null || clientRequestId.trim().isEmpty)
        ? 'mat-${DateTime.now().microsecondsSinceEpoch}-${_randomSuffix()}'
        : clientRequestId.trim();
    try {
      final id = await db.insert('field_material_requests', {
        'company_id': companyId,
        'contract_id': contractId,
        'item_name': itemName.trim(),
        'quantity_milli': quantityMilli,
        'needed_by': neededBy?.trim(),
        'requested_by': requestedBy?.trim(),
        'client_request_id': key,
      });
      await _queueFieldSync('field_material_request', id, 'CREATE', key,
          '{"contractId":$contractId,"item":"${itemName.trim()}"}');
      return id;
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        final existing = await db.query('field_material_requests',
            columns: ['id'],
            where: 'company_id=? AND client_request_id=?',
            whereArgs: [companyId, key]);
        if (existing.isNotEmpty) return existing.single['id'] as int;
      }
      rethrow;
    }
  }

  Future<int> reportFieldDefect(
    int companyId,
    int contractId, {
    required String title,
    required String severity,
    String? description,
    required String reportedAt,
  }) async {
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final titleError = validateFieldTitle(title);
    if (titleError != null) throw ArgumentError(titleError);
    if (!const {'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'}.contains(severity)) {
      throw ArgumentError('شدت نامعتبر است.');
    }
    if (validateIsoDate(reportedAt) != null) {
      throw ArgumentError('تاریخ گزارش نامعتبر است.');
    }
    return db.insert('field_defects', {
      'company_id': companyId,
      'contract_id': contractId,
      'title': title.trim(),
      'severity': severity,
      'description': description?.trim(),
      'reported_at': reportedAt.trim(),
    });
  }

  Future<int> reportFieldObstacle(
    int companyId,
    int contractId, {
    required String title,
    int impactDays = 0,
    int impactCostRial = 0,
    String? description,
    required String reportedAt,
  }) async {
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final titleError = validateFieldTitle(title);
    if (titleError != null) throw ArgumentError(titleError);
    if (impactDays < 0 || impactCostRial < 0) {
      throw ArgumentError('اثر تأخیر نامعتبر است.');
    }
    if (validateIsoDate(reportedAt) != null) {
      throw ArgumentError('تاریخ گزارش نامعتبر است.');
    }
    return db.insert('field_obstacles', {
      'company_id': companyId,
      'contract_id': contractId,
      'title': title.trim(),
      'impact_days': impactDays,
      'impact_cost_rial': impactCostRial,
      'description': description?.trim(),
      'reported_at': reportedAt.trim(),
    });
  }

  Future<int> reportFieldIncident(
    int companyId,
    int contractId, {
    required String title,
    required String severity,
    String? description,
    required String occurredAt,
    required String reportedAt,
  }) async {
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final titleError = validateFieldTitle(title);
    if (titleError != null) throw ArgumentError(titleError);
    if (!const {'LOW', 'MEDIUM', 'HIGH', 'CRITICAL'}.contains(severity)) {
      throw ArgumentError('شدت نامعتبر است.');
    }
    if (validateIsoDate(occurredAt) != null ||
        validateIsoDate(reportedAt) != null) {
      throw ArgumentError('تاریخ حادثه نامعتبر است.');
    }
    return db.insert('field_incidents', {
      'company_id': companyId,
      'contract_id': contractId,
      'title': title.trim(),
      'severity': severity,
      'description': description?.trim(),
      'occurred_at': occurredAt.trim(),
      'reported_at': reportedAt.trim(),
    });
  }

  Future<int> addFieldMinutes(
    int companyId,
    int contractId, {
    required String meetingDate,
    required String title,
    String? attendees,
    String? decisions,
  }) async {
    final contract = await db.query('contracts',
        columns: ['company_id'],
        where: 'id=? AND company_id=?',
        whereArgs: [contractId, companyId]);
    if (contract.isEmpty) throw StateError('قرارداد در این شرکت پیدا نشد.');
    final titleError = validateFieldTitle(title);
    if (titleError != null) throw ArgumentError(titleError);
    if (validateIsoDate(meetingDate) != null) {
      throw ArgumentError('تاریخ جلسه نامعتبر است.');
    }
    return db.insert('field_minutes', {
      'company_id': companyId,
      'contract_id': contractId,
      'meeting_date': meetingDate.trim(),
      'title': title.trim(),
      'attendees': attendees?.trim(),
      'decisions': decisions?.trim(),
    });
  }

  Future<List<Map<String, Object?>>> fieldReports(
    int companyId,
    int contractId,
  ) async {
    return db.query('field_reports',
        where: 'company_id=? AND contract_id=?',
        whereArgs: [companyId, contractId],
        orderBy: 'id DESC');
  }

  Future<List<Map<String, Object?>>> pendingFieldSync(int companyId) async {
    return db.rawQuery('''
      SELECT q.* FROM field_sync_queue q
      WHERE q.status='PENDING'
      ORDER BY q.id ASC
    ''');
  }

  Future<int> syncFieldData(int companyId) async {
    final rows = await db.query('field_sync_queue',
        where: "status='PENDING'", orderBy: 'id ASC');
    if (rows.isEmpty) return 0;
    var synced = 0;
    await db.transaction((txn) async {
      for (final row in rows) {
        final type = row['entity_type'].toString();
        final entityId = row['entity_id'] as int;
        if (type == 'field_report') {
          await txn.update('field_reports', {'sync_status': 'SYNCED'},
              where: 'id=?', whereArgs: [entityId]);
        } else if (type == 'field_material_request') {
          await txn.update('field_material_requests',
              {'sync_status': 'SYNCED'},
              where: 'id=?', whereArgs: [entityId]);
        }
        await txn.update(
          'field_sync_queue',
          {
            'status': 'SYNCED',
            'attempts': (row['attempts'] as int) + 1,
            'synced_at': DateTime.now().toIso8601String(),
          },
          where: 'id=?',
          whereArgs: [row['id']],
        );
        synced++;
      }
    });
    return synced;
  }

  Future<void> _queueFieldSync(
    String entityType,
    int entityId,
    String operation,
    String clientKey,
    String payloadJson,
  ) async {
    await db.insert(
      'field_sync_queue',
      {
        'entity_type': entityType,
        'entity_id': entityId,
        'operation': operation,
        'client_key': clientKey,
        'payload_json': payloadJson,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  String _randomSuffix() {
    final random = Random.secure();
    return List<int>.generate(6, (_) => random.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  Future<String> _sha256Hex(String value) async {
    final digest = await Sha256().hash(utf8.encode(value));
    return digest.bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}
