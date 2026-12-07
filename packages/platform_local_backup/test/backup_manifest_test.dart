import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';

BackupManifest manifest({
  String appId = 'com.developerscoffee.airo',
  int schemaVersion = 3,
  DateTime? createdAt,
  String sha = 'ab',
}) {
  return BackupManifest(
    formatVersion: kLocalBackupFormatVersion,
    appId: appId,
    schemaVersion: schemaVersion,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 1),
    deviceId: 'install-1',
    sizeBytes: 42,
    sha256: sha.padRight(64, '0'),
    kdf: const BackupKdfParams(
      algorithm: 'pbkdf2-hmac-sha256',
      iterations: 600000,
      salt: [1, 2, 3],
    ),
    cipher: const BackupCipherParams(algorithm: 'aes-256-gcm', nonce: [4, 5]),
  );
}

void main() {
  test('encodes and decodes with the issue-defined field names', () {
    final original = manifest();
    final json = jsonDecode(original.encode()) as Map<String, Object?>;

    expect(
      json.keys,
      containsAll(<String>[
        'format_version',
        'app_id',
        'schema_version',
        'created_at',
        'device_id',
        'size_bytes',
        'sha256',
        'kdf',
      ]),
    );
    final decoded = BackupManifest.decode(original.encode());
    expect(decoded.encode(), original.encode());
  });

  test('rejects an unknown format, bad checksum, or missing fields', () {
    final json = manifest().toJson();

    expect(
      () => BackupManifest.fromJson({...json, 'format_version': 99}),
      throwsA(isA<InvalidManifestException>()),
    );
    expect(
      () => BackupManifest.fromJson({...json, 'sha256': 'not-hex'}),
      throwsA(isA<InvalidManifestException>()),
    );
    expect(
      () => BackupManifest.fromJson({...json}..remove('app_id')),
      throwsA(isA<InvalidManifestException>()),
    );
    expect(
      () => BackupManifest.decode('{oops'),
      throwsA(isA<InvalidManifestException>()),
    );
  });

  test(
    'restore refuses another app and a newer schema, flags an older one',
    () {
      expect(
        () => manifest().checkRestorable(
          expectedAppId: 'com.developerscoffee.amiro',
          supportedSchemaVersion: 3,
        ),
        throwsA(isA<ForeignBackupException>()),
      );
      expect(
        () => manifest(schemaVersion: 4).checkRestorable(
          expectedAppId: 'com.developerscoffee.airo',
          supportedSchemaVersion: 3,
        ),
        throwsA(isA<NewerSchemaBackupException>()),
      );
      expect(
        manifest(schemaVersion: 2).checkRestorable(
          expectedAppId: 'com.developerscoffee.airo',
          supportedSchemaVersion: 3,
        ),
        BackupSchemaMatch.needsMigration,
      );
      expect(
        manifest().checkRestorable(
          expectedAppId: 'com.developerscoffee.airo',
          supportedSchemaVersion: 3,
        ),
        BackupSchemaMatch.current,
      );
    },
  );

  group('checkUpload (single active device)', () {
    final local = manifest(createdAt: DateTime.utc(2026, 12, 7), sha: 'cc');

    test('no remote snapshot uploads', () {
      expect(
        checkUpload(local: local, remote: null, lastSync: null),
        isA<UploadAllowed>(),
      );
    });

    test('the remote this device last wrote uploads', () {
      final remote = manifest(createdAt: DateTime.utc(2026, 12, 5), sha: 'aa');
      expect(
        checkUpload(
          local: local,
          remote: remote,
          lastSync: LastSyncRecord.of(remote),
        ),
        isA<UploadAllowed>(),
      );
    });

    test('a newer remote from another device needs confirmation', () {
      final mine = manifest(createdAt: DateTime.utc(2026, 12, 5), sha: 'aa');
      final theirs = manifest(createdAt: DateTime.utc(2026, 12, 6), sha: 'bb');

      final decision = checkUpload(
        local: local,
        remote: theirs,
        lastSync: LastSyncRecord.of(mine),
      );

      expect(decision, isA<UploadNeedsConfirmation>());
      expect((decision as UploadNeedsConfirmation).remote, same(theirs));
    });

    test('a remote this install never synced needs confirmation', () {
      final theirs = manifest(createdAt: DateTime.utc(2026, 12, 1), sha: 'bb');
      expect(
        checkUpload(local: local, remote: theirs, lastSync: null),
        isA<UploadNeedsConfirmation>(),
      );
    });

    test('LastSyncRecord round-trips and tolerates junk', () {
      final record = LastSyncRecord.of(local);
      final restored = LastSyncRecord.fromJson(record.toJson())!;
      expect(restored.createdAt, record.createdAt);
      expect(restored.sha256, record.sha256);
      expect(LastSyncRecord.fromJson('nope'), isNull);
    });
  });
}
