import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Abstraction for platform-backed secure storage of hashed operator credentials.
///
/// Plaintext PINs must never be passed to or persisted in this store.
abstract interface class SecureCredentialStore {
  Future<String?> readEncodedPinHash();
  Future<void> writeEncodedPinHash(String encodedHash);
  Future<void> clearPinHash();
  Future<int> readFailedPinAttempts();
  Future<DateTime?> readPinLockoutUntilUtc();
  Future<void> writePinFailureState({
    required int failedAttempts,
    DateTime? lockedUntilUtc,
  });
  Future<void> clearPinFailureState();
}

/// Platform keystore implementation (Android EncryptedSharedPreferences,
/// iOS Keychain, Windows DPAPI).
class FlutterSecureCredentialStore implements SecureCredentialStore {
  FlutterSecureCredentialStore({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
            );

  static const String _operatorPinKey = 'ibs_operator_pin_v2_hash';
  static const String _failedAttemptsKey = 'ibs_operator_pin_failed_attempts_v1';
  static const String _lockoutUntilKey = 'ibs_operator_pin_lockout_until_utc_v1';
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readEncodedPinHash() {
    return _storage.read(key: _operatorPinKey);
  }

  @override
  Future<void> writeEncodedPinHash(String encodedHash) {
    return _storage.write(key: _operatorPinKey, value: encodedHash);
  }

  @override
  Future<void> clearPinHash() {
    return _storage.delete(key: _operatorPinKey);
  }

  @override
  Future<int> readFailedPinAttempts() async {
    final value = await _storage.read(key: _failedAttemptsKey);
    return int.tryParse(value ?? '') ?? 0;
  }

  @override
  Future<DateTime?> readPinLockoutUntilUtc() async {
    final value = await _storage.read(key: _lockoutUntilKey);
    return value == null ? null : DateTime.tryParse(value)?.toUtc();
  }

  @override
  Future<void> writePinFailureState({
    required int failedAttempts,
    DateTime? lockedUntilUtc,
  }) async {
    await _storage.write(key: _failedAttemptsKey, value: failedAttempts.toString());
    if (lockedUntilUtc == null) {
      await _storage.delete(key: _lockoutUntilKey);
    } else {
      await _storage.write(
        key: _lockoutUntilKey,
        value: lockedUntilUtc.toUtc().toIso8601String(),
      );
    }
  }

  @override
  Future<void> clearPinFailureState() async {
    await _storage.delete(key: _failedAttemptsKey);
    await _storage.delete(key: _lockoutUntilKey);
  }
}

/// In-memory credential store reserved for automated tests.
class InMemoryCredentialStore implements SecureCredentialStore {
  String? _encodedHash;
  int _failedAttempts = 0;
  DateTime? _lockedUntilUtc;

  @override
  Future<String?> readEncodedPinHash() async => _encodedHash;

  @override
  Future<void> writeEncodedPinHash(String encodedHash) async {
    _encodedHash = encodedHash;
  }

  @override
  Future<void> clearPinHash() async {
    _encodedHash = null;
  }

  @override
  Future<int> readFailedPinAttempts() async => _failedAttempts;

  @override
  Future<DateTime?> readPinLockoutUntilUtc() async => _lockedUntilUtc;

  @override
  Future<void> writePinFailureState({
    required int failedAttempts,
    DateTime? lockedUntilUtc,
  }) async {
    _failedAttempts = failedAttempts;
    _lockedUntilUtc = lockedUntilUtc?.toUtc();
  }

  @override
  Future<void> clearPinFailureState() async {
    _failedAttempts = 0;
    _lockedUntilUtc = null;
  }
}
