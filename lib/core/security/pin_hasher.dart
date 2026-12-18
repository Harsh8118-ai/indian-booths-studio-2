import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Configurable parameters for memory-hard Argon2id PIN hashing.
class PinKdfConfig {
  const PinKdfConfig({
    this.memoryKiB = 16384,
    this.iterations = 2,
    this.parallelism = 1,
    this.hashLength = 32,
  });

  /// Production OWASP-aligned memory-hard settings (16 MiB, 2 passes).
  static const PinKdfConfig production = PinKdfConfig();

  /// Lightweight profile reserved strictly for fast automated test suites.
  static const PinKdfConfig fastTest = PinKdfConfig(
    memoryKiB: 512,
    iterations: 1,
    parallelism: 1,
    hashLength: 32,
  );

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;
}

/// Dedicated Argon2id password/PIN key-derivation helper.
///
/// Replaces Assignment 1's fast iterative SHA-256 with memory-hard Argon2id
/// stored in an encoded PHC-style string (`v2$argon2id$m=...,t=...,p=...$<salt>$<hash>`).
abstract final class PinHasher {
  static final Random _secureRandom = Random.secure();

  static bool isValidPinFormat(String pin) {
    if (pin.length < 4 || pin.length > 6) return false;
    return RegExp(r'^\d+$').hasMatch(pin);
  }

  static List<int> generateSaltBytes({int length = 16}) {
    return List<int>.generate(length, (_) => _secureRandom.nextInt(256));
  }

  static Future<String> hashPin(
    String pin, {
    PinKdfConfig config = PinKdfConfig.production,
    List<int>? saltBytes,
  }) async {
    if (!isValidPinFormat(pin)) {
      throw ArgumentError('PIN must be 4 to 6 numeric digits.');
    }
    final salt = saltBytes ?? generateSaltBytes();
    final algorithm = Argon2id(
      parallelism: config.parallelism,
      memory: config.memoryKiB,
      iterations: config.iterations,
      hashLength: config.hashLength,
    );

    final secretKey = await algorithm.deriveKeyFromPassword(
      password: pin,
      nonce: salt,
    );
    final hashBytes = await secretKey.extractBytes();

    final saltB64 = base64UrlEncode(salt);
    final hashB64 = base64UrlEncode(hashBytes);
    return 'v2\$argon2id\$m=${config.memoryKiB},t=${config.iterations},p=${config.parallelism},l=${config.hashLength}\$$saltB64\$$hashB64';
  }

  static Future<bool> verifyPin({
    required String candidatePin,
    required String encodedRecord,
  }) async {
    if (!isValidPinFormat(candidatePin)) return false;
    final parts = encodedRecord.split(r'$');
    if (parts.length != 5 || parts[0] != 'v2' || parts[1] != 'argon2id') {
      return false;
    }

    final params = _parseParams(parts[2]);
    if (params == null) return false;

    final List<int> salt;
    final List<int> expectedHash;
    try {
      salt = base64Url.decode(parts[3]);
      expectedHash = base64Url.decode(parts[4]);
    } catch (_) {
      return false;
    }

    final algorithm = Argon2id(
      parallelism: params.parallelism,
      memory: params.memoryKiB,
      iterations: params.iterations,
      hashLength: params.hashLength,
    );
    final derived = await algorithm.deriveKeyFromPassword(
      password: candidatePin,
      nonce: salt,
    );
    final actualBytes = await derived.extractBytes();
    return _constantTimeEquals(actualBytes, expectedHash);
  }

  static PinKdfConfig? _parseParams(String raw) {
    final map = <String, int>{};
    for (final segment in raw.split(',')) {
      final kv = segment.split('=');
      if (kv.length != 2) return null;
      final parsed = int.tryParse(kv[1]);
      if (parsed == null || parsed <= 0) return null;
      map[kv[0]] = parsed;
    }
    final m = map['m'];
    final t = map['t'];
    final p = map['p'];
    final l = map['l'];
    if (m == null || t == null || p == null || l == null) return null;
    return PinKdfConfig(
      memoryKiB: m,
      iterations: t,
      parallelism: p,
      hashLength: l,
    );
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
