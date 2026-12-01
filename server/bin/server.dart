import 'dart:convert';
import 'dart:io';

import 'package:soora_portal_server/security.dart';
import 'package:soora_portal_server/store.dart';

late PortalStore _store;

void main(List<String> args) async {
  final secret = Platform.environment['SOORA_TOKEN_SECRET'] ?? '';
  if (secret.length < 32) {
    throw StateError(
      'SOORA_TOKEN_SECRET must be configured with at least 32 characters.',
    );
  }

  final environment = Platform.environment['SOORA_ENV'] ?? 'development';
  final certPath = Platform.environment['TLS_CERT'];
  final keyPath = Platform.environment['TLS_KEY'];
  if ((certPath == null) != (keyPath == null)) {
    throw StateError('TLS_CERT and TLS_KEY must be configured together.');
  }
  if (environment == 'production') {
    if (certPath == null || keyPath == null) {
      throw StateError('Production mode requires TLS_CERT and TLS_KEY.');
    }
    throw StateError(
      'Production deployment is blocked: PortalStore still uses a local JSON '
      'file. Migrate to a shared transactional database before production.',
    );
  }

  _store = await PortalStore.create();
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  HttpServer server;
  if (certPath != null && keyPath != null) {
    final context = SecurityContext()
      ..useCertificateChain(certPath)
      ..usePrivateKey(keyPath);
    server = await HttpServer.bindSecure(InternetAddress.anyIPv4, port, context);
    stdout.writeln('Soora portal API listening on https://0.0.0.0:$port');
  } else {
    server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    stdout.writeln('Soora portal API listening on http://0.0.0.0:$port');
  }
  await for (final request in server) {
    await _handle(request, secret);
  }
}

Future<void> _handle(HttpRequest request, String secret) async {
  request.response.headers.contentType = ContentType.json;
  try {
    final path = request.uri.path;
    final method = request.method;

    if (method == 'GET' && path == '/health') {
      return _json(request, 200, {'status': 'ok'});
    }

    if (path == '/auth/register' && method == 'POST') {
      final body = await _readBody(request);
      final username = body['username'] as String?;
      final password = body['password'] as String?;
      if (username == null || password == null ||
          username.trim().isEmpty || password.isEmpty) {
        return _json(request, 400, {'error': 'missing_fields'});
      }
      final allow = Platform.environment['SOORA_ALLOW_REGISTRATION'] == 'true';
      if (!allow) {
        return _json(request, 403, {'error': 'registration_disabled'});
      }
      // Public self-registration must never allow privilege escalation.
      await _store.createUser(
        username: username.trim(),
        password: password,
        role: 'CLIENT',
      );
      return _json(request, 201, {'status': 'created'});
    }

    if (path == '/auth/login' && method == 'POST') {
      final body = await _readBody(request);
      final username = body['username'] as String?;
      final password = body['password'] as String?;
      if (username == null || password == null ||
          username.isEmpty || password.isEmpty) {
        return _json(request, 401, {'error': 'invalid_credentials'});
      }
      final user = await _store.getUser(username);
      if (user == null) {
        return _json(request, 401, {'error': 'invalid_credentials'});
      }
      final ok = await verifyPassword(password, user.salt, user.passwordHash);
      if (!ok) {
        return _json(request, 401, {'error': 'invalid_credentials'});
      }
      final token = issueToken(secret, user.id);
      return _json(request, 200, {
        'token': token,
        'user': {'id': user.id, 'role': user.role},
      });
    }

    if (path == '/contracts' && method == 'GET') {
      final userId = _authorizedUserId(request, secret);
      if (userId == null) return _json(request, 401, {'error': 'unauthorized'});
      final contracts = await _store.contractsForUserId(userId);
      return _json(request, 200, {'contracts': contracts});
    }

    if (path == '/sync/field-report' && method == 'POST') {
      final userId = _authorizedUserId(request, secret);
      if (userId == null) return _json(request, 401, {'error': 'unauthorized'});
      final body = await _readBody(request);
      final clientId = body['client_id'] as String?;
      final contractId = body['contract_id'] as int?;
      final operation = body['operation'] as String?;
      final payload = body['payload'] as String?;
      if (clientId == null || clientId.isEmpty || contractId == null ||
          operation == null || operation.isEmpty || payload == null) {
        return _json(request, 400, {'error': 'missing_fields'});
      }
      final granted = await _store.contractsForUserId(userId);
      if (!granted.contains(contractId)) {
        return _json(request, 403, {'error': 'contract_access_denied'});
      }
      final isNew = await _store.upsertSyncRecord(
        clientId: clientId,
        contractId: contractId,
        operation: operation,
        payload: payload,
      );
      return _json(request, isNew ? 201 : 200,
          {'status': isNew ? 'synced' : 'duplicate'});
    }

    if (path == '/sync/pending' && method == 'GET') {
      final userId = _authorizedUserId(request, secret);
      if (userId == null) return _json(request, 401, {'error': 'unauthorized'});
      final clientId = request.uri.queryParameters['client_id'] ?? '';
      if (clientId.isEmpty) {
        return _json(request, 400, {'error': 'missing_client_id'});
      }
      final records = await _store.pendingSync(clientId: clientId);
      final granted = await _store.contractsForUserId(userId);
      final visible = records
          .where((record) => granted.contains(record['contract_id']))
          .toList();
      return _json(request, 200, {'records': visible});
    }

    return _json(request, 404, {'error': 'not_found'});
  } catch (_) {
    return _json(request, 500, {'error': 'internal_error'});
  }
}

int? _authorizedUserId(HttpRequest request, String secret) {
  final auth = request.headers.value(HttpHeaders.authorizationHeader);
  if (auth == null || !auth.startsWith('Bearer ')) return null;
  return verifyToken(secret, auth.substring(7));
}

Future<Map<String, dynamic>> _readBody(HttpRequest request) async {
  if (request.contentLength > 1024 * 1024) {
    throw const FormatException('request body too large');
  }
  final text = await utf8.decoder.bind(request).join();
  if (text.isEmpty) return <String, dynamic>{};
  final value = jsonDecode(text);
  if (value is! Map<String, dynamic>) {
    throw const FormatException('body must be an object');
  }
  return value;
}

void _json(HttpRequest request, int status, Object body) {
  request.response.statusCode = status;
  request.response.write(jsonEncode(body));
  request.response.close();
}
