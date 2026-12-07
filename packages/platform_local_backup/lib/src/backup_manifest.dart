import 'dart:convert';

import 'backup_errors.dart';

/// Format version of [BackupManifest] and the ciphertext layout it describes.
const int kLocalBackupFormatVersion = 1;

/// Key-derivation parameters stored in the clear, so a restore can rebuild
/// the key from the user's passphrase.
class BackupKdfParams {
  const BackupKdfParams({
    required this.algorithm,
    required this.iterations,
    required this.salt,
  });

  /// Only `pbkdf2-hmac-sha256` in format 1. Argon2id can be added under a new
  /// name without changing the manifest shape.
  final String algorithm;
  final int iterations;
  final List<int> salt;

  Map<String, Object?> toJson() => {
    'algorithm': algorithm,
    'iterations': iterations,
    'salt': base64Encode(salt),
  };

  factory BackupKdfParams.fromJson(Object? json) {
    final map = _map(json, 'kdf');
    return BackupKdfParams(
      algorithm: _string(map, 'algorithm'),
      iterations: _int(map, 'iterations'),
      salt: _bytes(map, 'salt'),
    );
  }
}

/// Cipher parameters stored in the clear.
class BackupCipherParams {
  const BackupCipherParams({required this.algorithm, required this.nonce});

  /// Only `aes-256-gcm` in format 1.
  final String algorithm;
  final List<int> nonce;

  Map<String, Object?> toJson() => {
    'algorithm': algorithm,
    'nonce': base64Encode(nonce),
  };

  factory BackupCipherParams.fromJson(Object? json) {
    final map = _map(json, 'cipher');
    return BackupCipherParams(
      algorithm: _string(map, 'algorithm'),
      nonce: _bytes(map, 'nonce'),
    );
  }
}

/// What a restore should do with a backup's schema version.
enum BackupSchemaMatch {
  /// Same schema as the running app.
  current,

  /// Older schema: run the app's migration hook after restoring.
  needsMigration,
}

/// Versioned, PII-free description of one encrypted snapshot.
///
/// Kept in the clear beside the ciphertext so conflict checks work without
/// the key. Its identity fields are also bound into the cipher's associated
/// data, so editing them makes decryption fail.
class BackupManifest {
  const BackupManifest({
    required this.formatVersion,
    required this.appId,
    required this.schemaVersion,
    required this.createdAt,
    required this.deviceId,
    required this.sizeBytes,
    required this.sha256,
    required this.kdf,
    required this.cipher,
  });

  final int formatVersion;

  /// Stable app identifier, for example `com.developerscoffee.airo`.
  final String appId;

  /// The app's data schema version at snapshot time.
  final int schemaVersion;

  /// Snapshot time, always UTC.
  final DateTime createdAt;

  /// Random per-install id. Never a hardware id.
  final String deviceId;

  /// Size of the ciphertext blob in bytes.
  final int sizeBytes;

  /// Lowercase hex SHA-256 of the ciphertext blob.
  final String sha256;

  final BackupKdfParams kdf;
  final BackupCipherParams cipher;

  /// Bytes bound into AES-GCM's associated data.
  List<int> get associatedData => utf8.encode(
    jsonEncode({
      'format_version': formatVersion,
      'app_id': appId,
      'schema_version': schemaVersion,
      'created_at': createdAt.toUtc().toIso8601String(),
      'device_id': deviceId,
    }),
  );

  /// Refuses a backup from another app or from a newer schema; reports
  /// whether an older one needs migrating.
  BackupSchemaMatch checkRestorable({
    required String expectedAppId,
    required int supportedSchemaVersion,
  }) {
    if (appId != expectedAppId) throw const ForeignBackupException();
    if (schemaVersion > supportedSchemaVersion) {
      throw NewerSchemaBackupException(schemaVersion, supportedSchemaVersion);
    }
    return schemaVersion < supportedSchemaVersion
        ? BackupSchemaMatch.needsMigration
        : BackupSchemaMatch.current;
  }

  Map<String, Object?> toJson() => {
    'format_version': formatVersion,
    'app_id': appId,
    'schema_version': schemaVersion,
    'created_at': createdAt.toUtc().toIso8601String(),
    'device_id': deviceId,
    'size_bytes': sizeBytes,
    'sha256': sha256,
    'kdf': kdf.toJson(),
    'cipher': cipher.toJson(),
  };

  String encode() => jsonEncode(toJson());

  factory BackupManifest.decode(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw const InvalidManifestException('The backup manifest is not JSON.');
    }
    return BackupManifest.fromJson(json);
  }

  factory BackupManifest.fromJson(Object? json) {
    final map = _map(json, 'manifest');
    final formatVersion = _int(map, 'format_version');
    if (formatVersion != kLocalBackupFormatVersion) {
      throw const InvalidManifestException(
        'This backup uses a format this app cannot read.',
      );
    }
    final createdAt = DateTime.tryParse(_string(map, 'created_at'));
    if (createdAt == null) {
      throw const InvalidManifestException('The backup date is invalid.');
    }
    final sha = _string(map, 'sha256');
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha)) {
      throw const InvalidManifestException('The backup checksum is invalid.');
    }
    final size = _int(map, 'size_bytes');
    if (size < 0) {
      throw const InvalidManifestException('The backup size is invalid.');
    }
    return BackupManifest(
      formatVersion: formatVersion,
      appId: _string(map, 'app_id'),
      schemaVersion: _int(map, 'schema_version'),
      createdAt: createdAt.toUtc(),
      deviceId: _string(map, 'device_id'),
      sizeBytes: size,
      sha256: sha,
      kdf: BackupKdfParams.fromJson(map['kdf']),
      cipher: BackupCipherParams.fromJson(map['cipher']),
    );
  }
}

Map<String, Object?> _map(Object? json, String field) {
  if (json is Map<String, Object?>) return json;
  if (json is Map) return json.cast<String, Object?>();
  throw InvalidManifestException('The backup $field is missing.');
}

String _string(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is String && value.isNotEmpty) return value;
  throw InvalidManifestException('The backup manifest has no $key.');
}

int _int(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is int) return value;
  throw InvalidManifestException('The backup manifest has no $key.');
}

List<int> _bytes(Map<String, Object?> map, String key) {
  try {
    final decoded = base64Decode(_string(map, key));
    if (decoded.isEmpty) throw const FormatException();
    return decoded;
  } on FormatException {
    throw InvalidManifestException('The backup manifest has an invalid $key.');
  }
}
