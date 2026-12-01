import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Minimal API surface for the commercial portal.
///
/// This server is intentionally dependency-free and is a scaffold for the
/// production backend: replace the in-memory maps with the shared SQLite
/// schema and a real password store before exposing it publicly.
///
/// Run with:
///   dart run server/bin/server.dart --port=8080
void main(List<String> args) async {
  final portArg = args.firstWhere(
    (arg) => arg.startsWith('--port='),
    orElse: () => '--port=8080',
  );
  final port = int.tryParse(portArg.split('=').last) ?? 8080;
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  stdout.writeln('Soora portal API listening on http://0.0.0.0:$port');
  await for (final request in server) {
    _handle(request);
  }
}

final _sessions = <String, String>{};
final _contracts = <String, List<Map<String, Object?>>>{
  'employer-1': [
    {
      'id': 1,
      'number': 'C-100',
      'title': 'پروژه نمونه',
      'amount_rial': 5000000
    },
  ],
};

Future<void> _handle(HttpRequest request) async {
  request.response.headers.contentType = ContentType.json;
  try {
    final path = request.uri.path;
    if (request.method == 'GET' && path == '/health') {
      return _json(request, 200, {'status': 'ok', 'service': 'soora-portal'});
    }
    if (request.method == 'POST' && path == '/auth/login') {
      final body = await _readJson(request);
      final username = body['username'] as String? ?? '';
      final password = body['password'] as String? ?? '';
      if (username.isEmpty || password.length < 8) {
        return _json(request, 401, {'error': 'invalid_credentials'});
      }
      final token = _token();
      _sessions[token] = username;
      return _json(request, 200, {
        'token': token,
        'user': {'username': username, 'role': 'CLIENT'},
      });
    }
    if (request.method == 'GET' && path == '/contracts') {
      final user = _authorize(request);
      if (user == null) return _json(request, 401, {'error': 'unauthorized'});
      return _json(request, 200, {
        'items': _contracts[user] ?? const [],
      });
    }
    return _json(request, 404, {'error': 'not_found'});
  } catch (error) {
    return _json(request, 500, {'error': 'internal_error'});
  }
}

String? _authorize(HttpRequest request) {
  final header = request.headers.value(HttpHeaders.authorizationHeader);
  if (header == null || !header.startsWith('Bearer ')) return null;
  return _sessions[header.substring(7)];
}

Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
  final text = await utf8.decoder.bind(request).join();
  if (text.isEmpty) return <String, dynamic>{};
  final value = jsonDecode(text);
  if (value is! Map<String, dynamic>) {
    throw const FormatException('body must be an object');
  }
  return value;
}

String _token() {
  final rng = Random.secure();
  return List<int>.generate(32, (_) => rng.nextInt(256))
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

void _json(HttpRequest request, int status, Object body) {
  request.response.statusCode = status;
  request.response.write(jsonEncode(body));
  request.response.close();
}
