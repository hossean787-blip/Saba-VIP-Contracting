import 'dart:convert';
import 'dart:io';

import 'package:soora_portal_server/security.dart';
import 'package:soora_portal_server/store.dart';

final _secret = const String.fromEnvironment('SOORA_TOKEN_SECRET',
    defaultValue: 'change-this-secret-immediately');

late PortalStore _store;

void main(List<String> args) async {
  _store = await PortalStore.create();
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  final certPath = Platform.environment['TLS_CERT'];
  final keyPath = Platform.environment['TLS_KEY'];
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
    await _handle(request);
  }
}

Future<void> _handle(HttpRequest request) async {
  request.response.headers.contentType = ContentType.json;
  try {
    final path = request.uri.path;
    final method = request.method;

    // ---- health ----
    if (method == 'GET' && path == '/health') {
      return _json(request, 200, {'status': 'ok'});
    }

    // ---- auth ----
    if (path == '/auth/register' && method == 'POST') {
      final body = await _readBody(request);
      final username = body['username'] as String?;
      final password = body['password'] as String?;
      final role = body['role'] as String? ?? 'CLIENT';
      if (username == null || password == null ||
          username.isEmpty || password.isEmpty) {
        return _json(request, 400, {'error': 'missing_fields'});
      }
      // check if registration allowed via env
      final allow = bool.fromEnvironment('SOORA_ALLOW_REGISTRATION', defaultValue: false);
      if (!allow) {
        return _json(request, 403, {'error': 'registration disabled'});
      }
      await _store.createUser(username: username, password: password, role: role);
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
      final token = issueToken(_secret, user.id);
      return _json(request, 200, {'token': token, 'user': {'id': user.id, 'role': user.role}});
    }

    // ---- contracts endpoint: requires Bearer token ----
    if (path == '/contracts' && method == 'GET') {
      final auth = request.headers.value('Authorization');
      if (auth == null || !auth.startsWith('Bearer ')) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final token = auth.substring(7);
      final userId = verifyToken(_secret, token);
      if (userId == null) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final contracts = await _store.contractsForUserId(userId);
      return _json(request, 200, {'contracts': contracts});
    }

    // ---- sync field report ----
    if (path == '/sync/field-report' && method == 'POST') {
      final auth = request.headers.value('Authorization');
      if (auth == null || !auth.startsWith('Bearer ')) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final token = auth.substring(7);
      final userId = verifyToken(_secret, token);
      if (userId == null) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final body = await _readBody(request);
      final clientId = body['client_id'] as String?;
      final contractId = body['contract_id'] as int?;
      final operation = body['operation'] as String?;
      final payload = body['payload'] as String?;
      if (clientId == null || contractId == null || operation == null || payload == null) {
        return _json(request, 400, {'error': 'missing_fields'});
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

    // ---- pending sync for a client ----
    if (path == '/sync/pending' && method == 'GET') {
      final auth = request.headers.value('Authorization');
      if (auth == null || !auth.startsWith('Bearer ')) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final token = auth.substring(7);
      final userId = verifyToken(_secret, token);
      if (userId == null) {
        return _json(request, 401, {'error': 'unauthorized'});
      }
      final clientId = request.uri.queryParameters['client_id'] ?? '';
      final records = await _store.pendingSync(clientId: clientId);
      return _json(request, 200, {'records': records});
    }

    // ---- unknown ----
    return _json(request, 404, {'error': 'not_found'});
  } catch (e) {
    return _json(request, 500, {'error': 'internal_error'});
  }
}

Future<Map<String, dynamic>> _readBody(HttpRequest request) async {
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
