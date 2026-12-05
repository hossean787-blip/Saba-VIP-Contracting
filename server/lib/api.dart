import 'dart:convert';
import 'dart:io';

import 'package:soora_portal_server/store.dart';

const _adminRoles = {'COMPANY_ADMIN', 'MANAGER'};

const _rolePermissions = <String, Set<String>>{
  'COMPANY_ADMIN': {'*'},
  'MANAGER': {'*'},
  'PROJECT_MANAGER': {'VIEW', 'CREATE', 'EDIT', 'APPROVE', 'SYNC'},
  'ACCOUNTANT': {'VIEW', 'CREATE', 'EDIT', 'APPROVE', 'SYNC', 'VIEW_FINANCE'},
  'FINANCE_OFFICER': {'VIEW', 'CREATE', 'EDIT', 'SYNC', 'VIEW_FINANCE'},
  'PROCUREMENT_OFFICER': {'VIEW', 'CREATE', 'EDIT', 'SYNC'},
  'WAREHOUSE_MANAGER': {'VIEW', 'CREATE', 'EDIT', 'SYNC'},
  'SITE_SUPERVISOR': {'VIEW', 'CREATE', 'EDIT', 'SYNC'},
  'INSPECTOR': {'VIEW', 'VIEW_FINANCE'},
  'CONTRACTOR': {'VIEW', 'SYNC'},
  'EMPLOYER': {'VIEW', 'VIEW_FINANCE'},
  'RESTRICTED': {'VIEW'},
  'CLIENT': {'VIEW'},
};

bool roleAllows(String role, String permission) {
  final set = _rolePermissions[role];
  if (set == null) return false;
  return set.contains('*') || set.contains(permission);
}

class ApiResponse {
  const ApiResponse(this.status, this.body);
  final int status;
  final Map<String, dynamic> body;
}

class PortalApi {
  PortalApi({
    required this.store,
    required this.secret,
    this.allowRegistration = false,
    this.backupDirectory,
    this.maxBodyBytes = 1024 * 1024,
  });

  final PortalStore store;
  final String secret;
  final bool allowRegistration;
  final String? backupDirectory;
  final int maxBodyBytes;

  Future<void> handle(HttpRequest request) async {
    request.response.headers.contentType = ContentType.json;
    request.response.headers.set('X-Content-Type-Options', 'nosniff');
    request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    final response = await dispatch(
      method: request.method,
      path: request.uri.path,
      query: request.uri.queryParameters,
      bodyText: await _readBody(request),
      authorization: request.headers.value(HttpHeaders.authorizationHeader),
    );
    request.response.statusCode = response.status;
    request.response.write(jsonEncode(response.body));
    await request.response.close();
  }

  Future<String> _readBody(HttpRequest request) async {
    if (request.contentLength > maxBodyBytes) {
      throw const FormatException('request body too large');
    }
    return utf8.decoder.bind(request).join();
  }

  /// Pure dispatcher, callable from tests without a socket.
  Future<ApiResponse> dispatch({
    required String method,
    required String path,
    Map<String, String> query = const {},
    String bodyText = '',
    String? authorization,
  }) async {
    try {
      Map<String, dynamic> body = <String, dynamic>{};
      if (bodyText.trim().isNotEmpty) {
        final decoded = jsonDecode(bodyText);
        if (decoded is! Map<String, dynamic>) {
          return const ApiResponse(400, {'error': 'body_must_be_object'});
        }
        body = decoded;
      }
      final token = _tokenOf(authorization);

      if (method == 'GET' && path == '/health') {
        return const ApiResponse(200, {'status': 'ok', 'api': 'v1'});
      }

      if ((path == '/api/v1/auth/login' || path == '/auth/login') &&
          method == 'POST') {
        final companyId = (body['company_id'] as num?)?.toInt();
        final username = body['username']?.toString();
        final password = body['password']?.toString();
        if (companyId == null ||
            username == null ||
            password == null ||
            username.isEmpty ||
            password.isEmpty) {
          return const ApiResponse(400, {'error': 'missing_fields'});
        }
        try {
          final user = store.login(
            companyId,
            username,
            password,
            body['device_id']?.toString(),
          );
          final session = store.createSession(
            user,
            deviceId: body['device_id']?.toString(),
          );
          return ApiResponse(200, {
            'token': session,
            'user': user.toPublicJson(),
          });
        } on LoginFailure catch (failure) {
          return ApiResponse(401, {'error': failure.code});
        }
      }

      if ((path == '/api/v1/auth/register' || path == '/auth/register') &&
          method == 'POST') {
        if (!allowRegistration) {
          return const ApiResponse(403, {'error': 'registration_disabled'});
        }
        final companyId = (body['company_id'] as num?)?.toInt();
        final username = body['username']?.toString();
        final password = body['password']?.toString();
        if (companyId == null || username == null || password == null) {
          return const ApiResponse(400, {'error': 'missing_fields'});
        }
        final exists = store.database.select(
          'SELECT id FROM companies WHERE id=?',
          [companyId],
        );
        if (exists.isEmpty) {
          return const ApiResponse(404, {'error': 'company_not_found'});
        }
        store.createUser(
          companyId: companyId,
          username: username,
          password: password,
          role: 'CLIENT',
        );
        return const ApiResponse(201, {'status': 'created'});
      }

      final user = token == null ? null : store.authenticateToken(token);
      if (user == null) {
        return const ApiResponse(401, {'error': 'unauthorized'});
      }

      if (path == '/api/v1/auth/logout' && method == 'POST') {
        store.revokeSession(token!);
        return const ApiResponse(200, {'status': 'logged_out'});
      }

      if (path == '/api/v1/me' && method == 'GET') {
        return ApiResponse(200, {'user': user.toPublicJson()});
      }

      if ((path == '/api/v1/contracts' || path == '/contracts') &&
          method == 'GET') {
        final ids =
            _adminRoles.contains(user.role)
                ? [
                  for (final row in store.database.select(
                    'SELECT id FROM contracts WHERE company_id=?',
                    [user.companyId],
                  ))
                    row['id'] as int,
                ]
                : store.contractsForUserId(user.id);
        return ApiResponse(200, {'contracts': ids});
      }

      if ((path == '/api/v1/sync/push' || path == '/sync/field-report') &&
          method == 'POST') {
        if (!roleAllows(user.role, 'SYNC')) {
          return const ApiResponse(403, {'error': 'sync_not_permitted'});
        }
        final companyId =
            (body['company_id'] as num?)?.toInt() ?? user.companyId;
        if (companyId != user.companyId) {
          return const ApiResponse(403, {'error': 'company_scope_denied'});
        }
        final deviceId = body['device_id']?.toString() ?? '';
        if (deviceId.trim().isEmpty) {
          return const ApiResponse(400, {'error': 'missing_device_id'});
        }
        var records = body['records'];
        if (path == '/sync/field-report') {
          records = [
            {
              'client_key': body['client_id'],
              'entity_type': body['entity_type'] ?? 'field_reports',
              'entity_id': (body['entity_id'] as num?)?.toInt() ?? 0,
              'operation': body['operation'] ?? 'CREATE',
              'payload': body['payload'],
            },
          ];
        }
        if (records is! List || records.length > 500) {
          return const ApiResponse(400, {'error': 'invalid_records'});
        }
        if (!_adminRoles.contains(user.role)) {
          for (final raw in records) {
            if (raw is! Map) continue;
            final payload = raw['payload'];
            final contractId =
                payload is Map
                    ? (payload['contract_id'] as num?)?.toInt()
                    : null;
            if (contractId != null &&
                !store.canAccessContract(user.id, contractId)) {
              return const ApiResponse(403, {
                'error': 'contract_access_denied',
              });
            }
          }
        }
        final result = store.pushSync(
          companyId: companyId,
          deviceId: deviceId,
          records: records,
        );
        return ApiResponse(200, result);
      }

      if ((path == '/api/v1/sync/pull' || path == '/sync/pending') &&
          method == 'GET') {
        final companyId =
            int.tryParse(query['company_id'] ?? '') ?? user.companyId;
        if (companyId != user.companyId) {
          return const ApiResponse(403, {'error': 'company_scope_denied'});
        }
        final since = int.tryParse(query['since'] ?? '') ?? 0;
        final result = store.pullSync(companyId: companyId, since: since);
        final visible = [
          for (final record in (result['records'] as List))
            if (_adminRoles.contains(user.role) ||
                _recordVisible(user.id, record))
              record,
        ];
        return ApiResponse(200, {
          'records': visible,
          'cursor': result['cursor'],
        });
      }

      if (path == '/api/v1/audit' && method == 'GET') {
        if (!roleAllows(user.role, 'VIEW_AUDIT') &&
            !_adminRoles.contains(user.role)) {
          return const ApiResponse(403, {'error': 'forbidden'});
        }
        return ApiResponse(200, {'events': store.auditTrail(user.companyId)});
      }

      final statusMatch = RegExp(
        r'^/api/v1/users/(\d+)/status$',
      ).firstMatch(path);
      if (statusMatch != null && method == 'POST') {
        if (!roleAllows(user.role, 'MANAGE_USERS') &&
            !_adminRoles.contains(user.role)) {
          return const ApiResponse(403, {'error': 'forbidden'});
        }
        final userId = int.parse(statusMatch.group(1)!);
        final status = body['status']?.toString() ?? '';
        if (userId == user.id) {
          return const ApiResponse(409, {'error': 'cannot_change_own_status'});
        }
        try {
          store.setUserStatus(user.companyId, userId, status);
        } on ArgumentError {
          return const ApiResponse(400, {'error': 'invalid_status'});
        }
        return const ApiResponse(200, {'status': 'updated'});
      }

      if (path == '/api/v1/admin/backup' && method == 'POST') {
        if (!_adminRoles.contains(user.role)) {
          return const ApiResponse(403, {'error': 'forbidden'});
        }
        final directory = backupDirectory;
        if (directory == null) {
          return const ApiResponse(503, {'error': 'backup_not_configured'});
        }
        final name =
            'portal-${DateTime.now().toIso8601String().replaceAll(':', '-')}.sqlite';
        store.backup('$directory/$name');
        store.audit(user.companyId, user.id, 'BACKUP_CREATED', name);
        return ApiResponse(200, {'backup': name});
      }

      return const ApiResponse(404, {'error': 'not_found'});
    } on FormatException {
      return const ApiResponse(400, {'error': 'invalid_request'});
    } catch (_) {
      // Never leak credentials or stack traces to the client.
      return const ApiResponse(500, {'error': 'internal_error'});
    }
  }

  bool _recordVisible(int userId, dynamic record) {
    if (record is! Map) return false;
    final payload = record['payload'];
    if (payload is! Map) return false;
    final contractId = (payload['contract_id'] as num?)?.toInt();
    if (contractId == null) return false;
    return store.canAccessContract(userId, contractId);
  }

  String? _tokenOf(String? header) {
    if (header == null || !header.startsWith('Bearer ')) return null;
    final value = header.substring(7).trim();
    return value.isEmpty ? null : value;
  }
}
