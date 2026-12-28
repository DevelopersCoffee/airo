import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import 'auth_service.dart';

/// Salted PBKDF2-HMAC-SHA256, stored as `pbkdf2-sha256$iterations$salt$key`.
///
/// Kept out of `auth_service.dart` because the TV flavor compiles that file and
/// does not ship `package:cryptography`.
class Pbkdf2PasswordHasher implements PasswordHasher {
  const Pbkdf2PasswordHasher({this.iterations = 120000});

  static const _scheme = 'pbkdf2-sha256';

  final int iterations;

  @override
  Future<String> hash(String password) async {
    final salt = SecretKeyData.random(length: 16).bytes;
    final key = await _derive(password, salt, iterations);
    return [
      _scheme,
      iterations,
      base64Encode(salt),
      base64Encode(key),
    ].join(r'$');
  }

  @override
  Future<bool> verify(String password, String stored) async {
    final parts = stored.split(r'$');
    if (parts.length != 4 || parts[0] != _scheme) return false;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null) return false;
    final key = await _derive(password, base64Decode(parts[2]), iterations);
    // SecretKeyData compares in constant time.
    return SecretKeyData(key) == SecretKeyData(base64Decode(parts[3]));
  }

  Future<List<int>> _derive(
    String password,
    List<int> salt,
    int iterations,
  ) async {
    final key = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    return key.extractBytes();
  }
}
