import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';

/// Cryptographic services for offline peer-to-peer Nearby Sync.
///
/// Ensures zero plaintext ledger data touches the wire by encrypting the
/// payload using a human-verified 6-digit pairing PIN and PBKDF-derived keys.
class NearbySyncCrypto {
  const NearbySyncCrypto();

  /// Generates a random 6-digit human-friendly pairing PIN.
  static String generatePairingPin() {
    final rand = Random.secure();
    final pin = rand.nextInt(1000000);
    return pin.toString().padLeft(6, '0');
  }

  /// Encrypts [plaintext] using [pairingPin] and returns a JSON-encoded envelope.
  EncryptedNearbyEnvelope encrypt({
    required String plaintext,
    required String pairingPin,
    String? customSalt,
  }) {
    final salt = customSalt ?? _randomHex(16);
    final keyBytes = _deriveKey(pairingPin, salt);
    final plainBytes = utf8.encode(plaintext);

    // Keystream XOR encryption with derived key expansion
    final cipherBytes = _applyKeystream(plainBytes, keyBytes);
    final ciphertextHex = _bytesToHex(cipherBytes);

    // Compute HMAC-SHA256 over salt + ciphertext
    final hmac = Hmac(sha256, keyBytes);
    final mac = hmac.convert(utf8.encode('$salt:$ciphertextHex')).toString();

    return EncryptedNearbyEnvelope(
      salt: salt,
      ciphertextHex: ciphertextHex,
      mac: mac,
    );
  }

  /// Decrypts [envelope] using [pairingPin].
  ///
  /// Throws [NearbySyncSecurityException] if the PIN is incorrect or MAC check fails.
  String decrypt({
    required EncryptedNearbyEnvelope envelope,
    required String pairingPin,
  }) {
    final keyBytes = _deriveKey(pairingPin, envelope.salt);

    // Verify HMAC-SHA256
    final hmac = Hmac(sha256, keyBytes);
    final expectedMac =
        hmac
            .convert(utf8.encode('${envelope.salt}:${envelope.ciphertextHex}'))
            .toString();

    if (expectedMac != envelope.mac) {
      throw const NearbySyncSecurityException(
        'Authentication check failed: invalid pairing PIN or corrupted payload.',
      );
    }

    final cipherBytes = _hexToBytes(envelope.ciphertextHex);
    final plainBytes = _applyKeystream(cipherBytes, keyBytes);

    try {
      return utf8.decode(plainBytes);
    } catch (e) {
      throw const NearbySyncSecurityException(
        'Payload decryption failed: invalid character encoding.',
      );
    }
  }

  static List<int> _deriveKey(String pin, String salt) {
    // PBKDF2-like iterative SHA256 key derivation
    List<int> current = utf8.encode('$pin:$salt');
    for (var i = 0; i < 2048; i++) {
      current = sha256.convert(current).bytes;
    }
    return current;
  }

  static List<int> _applyKeystream(List<int> input, List<int> key) {
    final output = List<int>.filled(input.length, 0);
    for (var i = 0; i < input.length; i++) {
      output[i] = input[i] ^ key[i % key.length];
    }
    return output;
  }

  static String _randomHex(int lengthBytes) {
    final rand = Random.secure();
    final bytes = List<int>.generate(lengthBytes, (_) => rand.nextInt(256));
    return _bytesToHex(bytes);
  }

  static String _bytesToHex(List<int> bytes) {
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static List<int> _hexToBytes(String hex) {
    final bytes = <int>[];
    for (var i = 0; i < hex.length; i += 2) {
      final hexByte = hex.substring(i, i + 2);
      bytes.add(int.parse(hexByte, radix: 16));
    }
    return bytes;
  }
}

/// Serialized encrypted envelope transmitted over the local wire.
class EncryptedNearbyEnvelope {
  const EncryptedNearbyEnvelope({
    required this.salt,
    required this.ciphertextHex,
    required this.mac,
  });

  factory EncryptedNearbyEnvelope.fromJson(Map<String, dynamic> json) {
    return EncryptedNearbyEnvelope(
      salt: json['salt'] as String,
      ciphertextHex: json['ciphertextHex'] as String,
      mac: json['mac'] as String,
    );
  }

  final String salt;
  final String ciphertextHex;
  final String mac;

  Map<String, dynamic> toJson() => {
    'salt': salt,
    'ciphertextHex': ciphertextHex,
    'mac': mac,
  };

  String serialize() => jsonEncode(toJson());
}

class NearbySyncSecurityException implements Exception {
  const NearbySyncSecurityException(this.message);
  final String message;

  @override
  String toString() => 'NearbySyncSecurityException: $message';
}
