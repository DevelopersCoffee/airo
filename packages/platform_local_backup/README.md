# platform_local_backup

Offline-first, user-owned backup and restore for DevelopersCoffee apps (#2166).

Data stays in a local SQLite database. If the user opts in, an encrypted
snapshot goes somewhere **they** control: a file they save or share, or the
hidden app-data folder of **their own** Google Drive. No DevelopersCoffee
server is in the path, and the app works fully offline without signing in.

```
backup:  snapshot -> verify -> encrypt (client-side) -> manifest -> upload
restore: download -> verify size/hash -> decrypt -> integrity check -> atomic swap
```

## Status

| Piece | State |
|---|---|
| `BackupManifest` (versioned, PII-free, clear) | done |
| `BackupCipher` (AES-256-GCM, PBKDF2-HMAC-SHA256 600k floor, manifest bound as AAD) | done |
| `checkUpload` single-active-device conflict rule | done |
| `SnapshotSource` / `BackupTarget` contracts | done |
| `SqliteSnapshotSource` (`VACUUM INTO`, integrity check, atomic swap with `*.pre-restore` rollback, crash recovery) | done |
| `LocalDirectoryTarget`, `DocumentBackupTarget` (share sheet / save dialog / picker), single-file `.airobackup` format | done |
| `GoogleDriveAppDataTarget` (`drive.appdata` scope only, resumable upload, upload-then-delete) | done |
| `LocalBackupService` (end-to-end pipeline, size limits, conflict confirmation, migration flag) | done |
| SQLCipher snapshots (one-off key via `sqlcipher_export`, re-keyed to the device key on restore) | done |

A **Security & Trust review** of the crypto choices, KDF parameters, key
handling, OAuth scope, manifest fields and logging is required before the
first release.

## Backing up and restoring

```dart
final backups = LocalBackupService(
  appId: 'com.developerscoffee.airo',
  deviceId: installId, // random per install, never a hardware id
  source: sqliteSource,
  cipher: BackupCipher(),
  workDirectory: appPrivateTempDir, // excluded from OS backup
  lastSync: prefsLastSyncStore,
  limits: const BackupSizeLimits(), // 25 MB soft warning, 256 MB hard cap
);

switch (await backups.backUp(target: target, passphrase: passphrase)) {
  case BackupCompleted(:final overSoftLimit): ...
  case BackupNeedsConfirmation(:final remote, :final local):
    // Show both timestamps; on confirm call backUp(..., overwriteNewerRemote: true).
}

switch (await backups.restore(target: target, passphrase: passphrase)) {
  case RestoreNothingFound(): ...
  case RestoreCompleted(:final match): // needsMigration -> app's migration hook
}
```

Wrong passphrases, altered files, other apps' backups, newer schemas and
over-cap sizes all fail before local data is touched. Plaintext exists only
in `workDirectory` and is deleted when each call ends. Both calls take a
`BackupCancelToken` and report `BackupProgress` stages.

## SQLite snapshots (native only)

Import `package:platform_local_backup/sqlite_snapshot_source.dart` from
native code paths only; the core library stays web-safe.

```dart
final source = SqliteSnapshotSource(
  databaseFile: File(dbPath),
  schemaVersion: db.schemaVersion,
  closeDatabase: () => db.close(),
  reopenDatabase: () async => db = openAppDatabase(),
);
// At app start, before opening the database:
await source.recoverInterruptedRestore();
```

- Snapshots use `VACUUM INTO` on a separate read-only connection, so rows
  still in the WAL are included and the live file is never copied while open.
- Every snapshot passes `PRAGMA integrity_check` when made and again before
  restore. A snapshot whose `user_version` is newer than `schemaVersion` is
  refused.
- Restore moves the live file and its `-wal`/`-shm`/`-journal` sidecars to
  `*.pre-restore`, moves the snapshot in, and checks it. Any failure puts the
  old files back and throws `RestoreRolledBackException`.
- SQLite work runs through `runOffMain` (`core_workers`).

### SQLCipher

Pass `atRestKey` when the live database is encrypted. The snapshot is
written with `ATTACH ... KEY` + `sqlcipher_export()` under a random one-off
32-byte key, so no plaintext copy touches disk, not even in the cache. That
key travels only inside the AES-GCM ciphertext (payload `AIROSKY` + `0x01`,
key, file). The device's own at-rest key is never part of a backup. On
restore the snapshot is re-exported under this device's key before the swap,
so a backup restores onto a device with a different key. The app must link
SQLCipher (`source: system, name: sqlcipher` in its sqlite3 hook options, or
a bundled SQLCipher); with a key and plain SQLite the source throws
`StateError` instead of writing plaintext.

Running the SQLCipher tests: install libsqlcipher, set `name: sqlcipher`
under `hooks.user_defines.sqlite3` in this package's `pubspec.yaml`, and run
`flutter test`. CI links plain SQLite and skips them.

## Backup files and local targets

A backup file (`.airobackup`, `application/octet-stream`) is self-contained:
the magic `AIROBAK` + version byte `0x01`, a 4-byte big-endian manifest
length, the clear manifest JSON, then the ciphertext. File names carry only
the app slug and a UTC stamp, for example
`airo-backup-20261207-050403.airobackup`.

- `LocalDirectoryTarget(dir, keep: 2)` writes `*.partial`, flushes, and
  renames into place, so the previous backup survives a crash or cancel. It
  keeps the newest `keep` files, and on restore it skips a damaged newest
  file and falls back to the previous one.
- `DocumentBackupTarget(export:, pick:)` hands the file to the share sheet or
  a save dialog and reads one back from a picker. It is plugin-free: the app
  supplies the callbacks (for example with `share_plus` / `file_picker`, as
  `feature_iptv`'s `PlatformBackupDocumentGateway` does), so this package
  adds no plugin to any flavor. A dismissed sheet or picker throws
  `BackupCancelledException`.

## Google Drive appDataFolder

```dart
final target = GoogleDriveAppDataTarget(
  // From the app's own sign-in, requesting kDriveAppDataScope only.
  accessToken: () async => (await account.authHeaders)['Authorization']!
      .substring('Bearer '.length),
);
```

- Scope `https://www.googleapis.com/auth/drive.appdata` only: a hidden
  per-app folder in the user's own Drive. No other Drive file is visible.
- One `.airobackup` file per backup. `readLatestManifest` fetches only the
  first bytes with a `Range` request, so the conflict check needs no
  passphrase and no full download.
- Resumable upload in 256 KiB-multiple chunks (default 2 MiB); a `308`
  resumes from the confirmed offset; cancel is checked between chunks and
  abandons the session. Older backups beyond `keep` are deleted only after
  the new file is confirmed.
- `401`/`403` -> `BackupAuthException` (sign in again); anything else ->
  `BackupTransportException`. Neither message carries a file id or token.
- HTTP goes through `DriveHttp`; the default `IoDriveHttp` uses `dart:io`,
  so the package adds no HTTP dependency.

## Encryption

- AES-256-GCM. The key is derived from a passphrase only the user holds, using
  PBKDF2-HMAC-SHA256 with at least 600,000 iterations (OWASP 2023). Key
  derivation runs off the UI isolate.
- The manifest's identity fields (`format_version`, `app_id`,
  `schema_version`, `created_at`, `device_id`) are the cipher's associated
  data. Editing them makes decryption fail.
- Restores refuse a manifest below the iteration floor, so the clear manifest
  cannot be edited to downgrade the work factor.
- A wrong passphrase, an altered blob or an edited manifest fails closed with
  `BackupKeyRejectedException` or `BackupIntegrityException`. Local data is not
  touched.

### Never put these in a snapshot

Keystore/Keychain keys, `flutter_secure_storage` contents, auth tokens, store
receipts (RevenueCat/Play), and SQLCipher at-rest keys. The app re-derives or
re-creates them after a restore.

## Manifest

```json
{
  "format_version": 1,
  "app_id": "com.developerscoffee.airo",
  "schema_version": 7,
  "created_at": "2026-12-07T05:00:00.000Z",
  "device_id": "<random per-install id>",
  "size_bytes": 123456,
  "sha256": "<hex sha256 of the ciphertext>",
  "kdf": {"algorithm": "pbkdf2-hmac-sha256", "iterations": 600000, "salt": "<b64>"},
  "cipher": {"algorithm": "aes-256-gcm", "nonce": "<b64>"}
}
```

`device_id` is a random per-install id, never a hardware id. The manifest
carries no PII.

## Conflicts

Single active device. Before upload, read the remote manifest and call
`checkUpload`. A remote snapshot newer than the last one this install wrote or
restored returns `UploadNeedsConfirmation`. Show both timestamps and device
labels and only overwrite after the user confirms. Multi-device merge is out
of scope for v1.

## Turn off Android auto-backup in every adopting app

Otherwise Google's device backup becomes a second, unencrypted backup path the
user never chose.

`AndroidManifest.xml`:

```xml
<application
    android:allowBackup="false"
    android:fullBackupContent="@xml/full_backup_content"
    android:dataExtractionRules="@xml/data_extraction_rules"
    ...>
```

`res/xml/data_extraction_rules.xml` (Android 12+):

```xml
<data-extraction-rules>
  <cloud-backup>
    <exclude domain="root" />
    <exclude domain="file" />
    <exclude domain="database" />
    <exclude domain="sharedpref" />
    <exclude domain="external" />
  </cloud-backup>
  <device-transfer>
    <exclude domain="root" />
    <exclude domain="file" />
    <exclude domain="database" />
    <exclude domain="sharedpref" />
    <exclude domain="external" />
  </device-transfer>
</data-extraction-rules>
```

`res/xml/full_backup_content.xml` (Android 11 and lower):

```xml
<full-backup-content>
  <exclude domain="root" />
  <exclude domain="file" />
  <exclude domain="database" />
  <exclude domain="sharedpref" />
  <exclude domain="external" />
</full-backup-content>
```

## Logging

Errors carry fixed, user-safe messages. Nothing in this library logs
analytics events, PII, file contents, keys, tokens or Drive file ids.
