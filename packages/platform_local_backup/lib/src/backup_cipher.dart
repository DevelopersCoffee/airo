import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show compute, visibleForTesting;

import 'backup_errors.dart';
import 'backup_manifest.dart';

/// An encrypted snapshot: the clear manifest and the ciphertext blob
/// (AES-GCM ciphertext followed by its 16-byte tag).
class SealedBackup {
  const SealedBackup({required this.manifest, required this.ciphertext});

  final BackupManifest manifest;
  final Uint8List ciphertext;
}

/// Identity of a snapshot, filled into its manifest when it is sealed.
class BackupIdentity {
  const BackupIdentity({
    required this.appId,
    required this.schemaVersion,
    required this.deviceId,
    this.createdAt,
  });

  final String appId;
  final int schemaVersion;

  /// Random per-install id; see [BackupManifest.deviceId].
  final String deviceId;

  /// Defaults to now (UTC).
  final DateTime? createdAt;
}

/// Client-side encryption for backups (#2166).
///
/// AES-256-GCM with a key derived from a user-held passphrase by
/// PBKDF2-HMAC-SHA256. The manifest's identity fields are bound into the
/// associated data. Decryption fails closed: a wrong passphrase, an edited
/// manifest, or altered ciphertext all raise [BackupKeyRejectedException].
///
/// Device-bound secrets (Keystore/Keychain keys, secure storage, auth tokens,
/// store receipts, at-rest database keys) must never be part of the
/// plaintext. [SnapshotSource] implementations are responsible for that.
class BackupCipher {
  BackupCipher({this.minPassphraseLength = 12})
    : iterations = defaultIterations,
      _iterationFloor = minimumIterations;

  /// Cheap key derivation so unit tests run in milliseconds. Never ship it:
  /// backups it writes are refused by a production [BackupCipher].
  @visibleForTesting
  BackupCipher.insecureForTesting({
    this.iterations = 1000,
    this.minPassphraseLength = 12,
  }) : _iterationFloor = iterations;

  /// OWASP's 2023 recommendation for PBKDF2-HMAC-SHA256.
  static const int defaultIterations = 600000;

  /// Restores refuse manifests below this, so an attacker cannot downgrade
  /// the work factor by editing the clear manifest.
  static const int minimumIterations = 600000;

  static const String kdfAlgorithm = 'pbkdf2-hmac-sha256';
  static const String cipherAlgorithm = 'aes-256-gcm';
  static const int _saltLength = 16;
  static const int _macLength = 16;

  final int iterations;
  final int minPassphraseLength;
  final int _iterationFloor;
  final AesGcm _aes = AesGcm.with256bits();

  Future<SealedBackup> seal({
    required List<int> plaintext,
    required String passphrase,
    required BackupIdentity identity,
  }) async {
    _checkPassphrase(passphrase);
    final salt = _randomBytes(_saltLength);
    final nonce = _aes.newNonce();
    final key = await _deriveKey(passphrase, salt, iterations);

    // The manifest's size and hash describe the ciphertext, so build the
    // identity part first, encrypt with it as associated data, then finish.
    final draft = BackupManifest(
      formatVersion: kLocalBackupFormatVersion,
      appId: identity.appId,
      schemaVersion: identity.schemaVersion,
      createdAt: (identity.createdAt ?? DateTime.now()).toUtc(),
      deviceId: identity.deviceId,
      sizeBytes: 0,
      sha256: '0' * 64,
      kdf: BackupKdfParams(
        algorithm: kdfAlgorithm,
        iterations: iterations,
        salt: salt,
      ),
      cipher: BackupCipherParams(algorithm: cipherAlgorithm, nonce: nonce),
    );
    final box = await _aes.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
      aad: draft.associatedData,
    );
    final blob = Uint8List(box.cipherText.length + _macLength)
      ..setAll(0, box.cipherText)
      ..setAll(box.cipherText.length, box.mac.bytes);

    return SealedBackup(
      manifest: BackupManifest(
        formatVersion: draft.formatVersion,
        appId: draft.appId,
        schemaVersion: draft.schemaVersion,
        createdAt: draft.createdAt,
        deviceId: draft.deviceId,
        sizeBytes: blob.length,
        sha256: crypto.sha256.convert(blob).toString(),
        kdf: draft.kdf,
        cipher: draft.cipher,
      ),
      ciphertext: blob,
    );
  }

  /// Checks size and SHA-256 against the manifest, then decrypts.
  Future<Uint8List> open({
    required SealedBackup backup,
    required String passphrase,
  }) async {
    verifyCiphertext(backup);
    final manifest = backup.manifest;
    if (manifest.kdf.algorithm != kdfAlgorithm ||
        manifest.cipher.algorithm != cipherAlgorithm) {
      throw const InvalidManifestException(
        'This backup uses an encryption method this app cannot read.',
      );
    }
    if (manifest.kdf.iterations < _iterationFloor) {
      throw const InvalidManifestException(
        'This backup uses a key strength below the minimum.',
      );
    }
    if (manifest.cipher.nonce.length != _aes.nonceLength ||
        backup.ciphertext.length < _macLength) {
      throw const InvalidManifestException('This backup is malformed.');
    }

    final key = await _deriveKey(
      passphrase,
      manifest.kdf.salt,
      manifest.kdf.iterations,
    );
    final split = backup.ciphertext.length - _macLength;
    try {
      final plaintext = await _aes.decrypt(
        SecretBox(
          backup.ciphertext.sublist(0, split),
          nonce: manifest.cipher.nonce,
          mac: Mac(backup.ciphertext.sublist(split)),
        ),
        secretKey: key,
        aad: manifest.associatedData,
      );
      return Uint8List.fromList(plaintext);
    } on SecretBoxAuthenticationError {
      throw const BackupKeyRejectedException();
    }
  }

  /// Size and SHA-256 check that needs no key, for a download before the
  /// user types the passphrase.
  static void verifyCiphertext(SealedBackup backup) {
    if (backup.ciphertext.length != backup.manifest.sizeBytes) {
      throw const BackupIntegrityException(
        'The backup is incomplete or was changed.',
      );
    }
    if (crypto.sha256.convert(backup.ciphertext).toString() !=
        backup.manifest.sha256) {
      throw const BackupIntegrityException(
        'The backup is incomplete or was changed.',
      );
    }
  }

  void _checkPassphrase(String passphrase) {
    if (passphrase.trim().length < minPassphraseLength) {
      throw WeakPassphraseException(minPassphraseLength);
    }
  }

  /// PBKDF2 at the production work factor takes seconds on a phone, so it
  /// runs in a background isolate (`compute` falls back to the same thread
  /// on web, which has no isolates).
  Future<SecretKey> _deriveKey(
    String passphrase,
    List<int> salt,
    int iterations,
  ) async {
    final bytes = await compute(
      _pbkdf2,
      _KdfRequest(passphrase: passphrase, salt: salt, iterations: iterations),
    );
    return SecretKey(bytes);
  }

  static List<int> _randomBytes(int length) {
    return SecretKeyData.random(length: length).bytes;
  }
}

class _KdfRequest {
  const _KdfRequest({
    required this.passphrase,
    required this.salt,
    required this.iterations,
  });

  final String passphrase;
  final List<int> salt;
  final int iterations;
}

Future<List<int>> _pbkdf2(_KdfRequest request) async {
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: request.iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: request.passphrase, nonce: request.salt);
  return key.extractBytes();
}
