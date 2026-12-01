import 'dart:convert';
import 'dart:math';
import 'package:cryptography/cryptography.dart';

enum PortalRole { client, subcontractor, admin }

extension PortalRoleX on PortalRole {
  String get code => name.toUpperCase();
  static PortalRole byCode(String code) {
    switch (code) {
      case 'CLIENT':
        return PortalRole.client;
      case 'SUBCONTRACTOR':
        return PortalRole.subcontractor;
      case 'ADMIN':
        return PortalRole.admin;
    }
    throw ArgumentError('نقش پرتال نامعتبر است.');
  }
}

enum PortalPermission { view, request, upload }

extension PortalPermissionX on PortalPermission {
  String get code => name.toUpperCase();
}

enum PortalRequestType { settlement, document, payment, other }

extension PortalRequestTypeX on PortalRequestType {
  String get code => name.toUpperCase();
  static PortalRequestType byCode(String code) {
    for (final item in PortalRequestType.values) {
      if (item.code == code) return item;
    }
    throw ArgumentError('نوع درخواست پرتال نامعتبر است.');
  }
}

enum PortalRequestStatus { open, inReview, approved, rejected, closed }

extension PortalRequestStatusX on PortalRequestStatus {
  String get code {
    switch (this) {
      case PortalRequestStatus.open:
        return 'OPEN';
      case PortalRequestStatus.inReview:
        return 'IN_REVIEW';
      case PortalRequestStatus.approved:
        return 'APPROVED';
      case PortalRequestStatus.rejected:
        return 'REJECTED';
      case PortalRequestStatus.closed:
        return 'CLOSED';
    }
  }
}

String? validatePortalUsername(String value) {
  final trimmed = value.trim();
  if (trimmed.length < 3 || trimmed.length > 80) {
    return 'نام کاربری باید بین ۳ تا ۸۰ نویسه باشد.';
  }
  if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(trimmed)) {
    return 'نام کاربری فقط می‌تواند شامل حروف، عدد، نقطه، خط تیره و زیرخط باشد.';
  }
  return null;
}

String? validatePortalPassword(String value) {
  if (value.length < 8) return 'رمز عبور باید حداقل ۸ نویسه باشد.';
  if (value.length > 128) return 'رمز عبور بیش از حد طولانی است.';
  return null;
}

Future<String> newSalt() async {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  return base64Encode(bytes);
}

Future<String> hashPassword(String password, String salt) async {
  final pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 100000,
    bits: 256,
  );
  final key = await pbkdf2.deriveKey(
    secretKey: SecretKey(utf8.encode(password)),
    nonce: base64Decode(salt),
  );
  return base64Encode(await key.extractBytes());
}

Future<bool> verifyPassword(
    String password, String salt, String expectedHash) async {
  final actual = await hashPassword(password, salt);
  if (actual.length != expectedHash.length) return false;
  var diff = 0;
  for (var i = 0; i < actual.length; i++) {
    diff |= actual.codeUnitAt(i) ^ expectedHash.codeUnitAt(i);
  }
  return diff == 0;
}

String newSessionToken() {
  final random = Random.secure();
  final bytes = List<int>.generate(32, (_) => random.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}
