import 'dart:io';

import 'package:soora_portal_server/api.dart';
import 'package:soora_portal_server/store.dart';

Future<void> main(List<String> args) async {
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
    if (Platform.environment['SOORA_DB_PATH'] == null) {
      throw StateError('Production mode requires an explicit SOORA_DB_PATH.');
    }
  }

  final databasePath =
      Platform.environment['SOORA_DB_PATH'] ?? 'data/portal.sqlite';
  final store = PortalStore.open(databasePath);
  final api = PortalApi(
    store: store,
    secret: secret,
    allowRegistration:
        Platform.environment['SOORA_ALLOW_REGISTRATION'] == 'true',
    backupDirectory: Platform.environment['SOORA_BACKUP_DIR'],
  );

  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  HttpServer server;
  if (certPath != null && keyPath != null) {
    final context =
        SecurityContext()
          ..useCertificateChain(certPath)
          ..usePrivateKey(keyPath);
    server = await HttpServer.bindSecure(
      InternetAddress.anyIPv4,
      port,
      context,
    );
    stdout.writeln('Soora portal API listening on https://0.0.0.0:$port');
  } else {
    server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    stdout.writeln('Soora portal API listening on http://0.0.0.0:$port');
  }

  Future<void> shutdown() async {
    await server.close(force: true);
    store.close();
    exit(0);
  }

  ProcessSignal.sigint.watch().listen((_) => shutdown());
  ProcessSignal.sigterm.watch().listen((_) => shutdown());

  await for (final request in server) {
    api.handle(request).catchError((Object error) async {
      try {
        request.response.statusCode = 500;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"error":"internal_error"}');
        await request.response.close();
      } catch (_) {
        // Response already closed.
      }
    });
  }
}
