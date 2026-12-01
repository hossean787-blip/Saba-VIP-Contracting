/// Security policy constants for Soora VIP Contracting.
class SecurityPolicy {
  /// Minimum password length required for any user credential.
  static const int minPasswordLength = 12;

  /// Maximum length for a session token stored in-memory or in shared prefs.
  static const int maxTokenLength = 128;

  /// Interval (seconds) after which a token is considered expired if not refreshed.
  static const int tokenRefreshInterval = 30 * 60; // 30 minutes

  /// How many PBKDF2 iterations are used for hashing passwords or backup keys.
  static const int pbkdf2Iterations = 180000;

  /// Algorithmic PBKDF2 HMAC-SHA256 iteration count minimum (per W3C).
  static const int pbkdf2MinIterations = 10000;

  /// AES-GCM key length in bytes (256-bit).
  static const int aesKeySize = 32;
}
