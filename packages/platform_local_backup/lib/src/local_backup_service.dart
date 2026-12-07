import 'dart:io';

import 'backup_cipher.dart';
import 'backup_errors.dart';
import 'backup_manifest.dart';
import 'conflict_guard.dart';
import 'contracts.dart';

/// Where the app keeps the [LastSyncRecord] (for example SharedPreferences
/// via [LastSyncRecord.toJson]).
abstract interface class LastSyncStore {
  Future<LastSyncRecord?> read();

  Future<void> write(LastSyncRecord record);
}

/// Per-app size limits (#2166).
class BackupSizeLimits {
  const BackupSizeLimits({
    this.softWarningBytes = 25 * 1024 * 1024,
    this.hardCapBytes = 256 * 1024 * 1024,
  }) : assert(softWarningBytes <= hardCapBytes, 'soft limit above hard cap');

  /// Above this the backup still runs, and the result says so.
  final int softWarningBytes;

  /// Above this the backup or restore is refused with
  /// [BackupTooLargeException].
  final int hardCapBytes;
}

/// Outcome of [LocalBackupService.backUp].
sealed class BackupOutcome {
  const BackupOutcome();
}

/// The backup was stored.
final class BackupCompleted extends BackupOutcome {
  const BackupCompleted(this.manifest, {required this.overSoftLimit});

  final BackupManifest manifest;

  /// True when the snapshot exceeded [BackupSizeLimits.softWarningBytes].
  final bool overSoftLimit;
}

/// The target holds a snapshot this device has not seen. Nothing was
/// uploaded. Show both timestamps and ask; call again with
/// `overwriteNewerRemote: true` to replace it.
final class BackupNeedsConfirmation extends BackupOutcome {
  const BackupNeedsConfirmation({required this.remote, required this.local});

  final BackupManifest remote;
  final BackupManifest local;
}

/// Outcome of [LocalBackupService.restore].
sealed class RestoreOutcome {
  const RestoreOutcome();
}

/// The target has no backup.
final class RestoreNothingFound extends RestoreOutcome {
  const RestoreNothingFound();
}

/// The backup was swapped in. When [match] is
/// [BackupSchemaMatch.needsMigration], the app runs its migration hook when
/// it reopens the database (Drift does this from `user_version`).
final class RestoreCompleted extends RestoreOutcome {
  const RestoreCompleted(this.manifest, this.match);

  final BackupManifest manifest;
  final BackupSchemaMatch match;
}

/// Runs the whole pipeline (#2166): snapshot -> verify -> encrypt ->
/// conflict check -> upload, and download -> verify -> decrypt -> atomic
/// swap.
///
/// Everything happens on the device. Plaintext only ever exists in
/// [workDirectory], which must be app-private and excluded from OS backup,
/// and is deleted when each call ends.
class LocalBackupService {
  LocalBackupService({
    required this.appId,
    required this.deviceId,
    required this.source,
    required this.cipher,
    required this.workDirectory,
    required this.lastSync,
    this.limits = const BackupSizeLimits(),
  });

  final String appId;

  /// Random per-install id (never a hardware id).
  final String deviceId;
  final SnapshotSource source;
  final BackupCipher cipher;
  final Directory workDirectory;
  final LastSyncStore lastSync;
  final BackupSizeLimits limits;

  Future<BackupOutcome> backUp({
    required BackupTarget target,
    required String passphrase,
    bool overwriteNewerRemote = false,
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _check(cancelToken);
    onProgress?.call(const BackupProgress(BackupStage.snapshot));
    final snapshot = await source.createSnapshot(workDirectory);
    try {
      final size = await snapshot.file.length();
      if (size > limits.hardCapBytes) {
        throw BackupTooLargeException(size, limits.hardCapBytes);
      }
      _check(cancelToken);

      onProgress?.call(const BackupProgress(BackupStage.encrypt));
      final sealed = await cipher.seal(
        plaintext: await snapshot.file.readAsBytes(),
        passphrase: passphrase,
        identity: BackupIdentity(
          appId: appId,
          schemaVersion: snapshot.schemaVersion,
          deviceId: deviceId,
        ),
      );
      await snapshot.dispose(); // Plaintext is no longer needed.
      _check(cancelToken);

      if (!overwriteNewerRemote) {
        final decision = checkUpload(
          local: sealed.manifest,
          remote: await target.readLatestManifest(),
          lastSync: await lastSync.read(),
        );
        if (decision is UploadNeedsConfirmation) {
          return BackupNeedsConfirmation(
            remote: decision.remote,
            local: decision.local,
          );
        }
      }

      await target.upload(
        sealed,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
      await lastSync.write(LastSyncRecord.of(sealed.manifest));
      return BackupCompleted(
        sealed.manifest,
        overSoftLimit: size > limits.softWarningBytes,
      );
    } finally {
      await snapshot.dispose();
    }
  }

  /// Restores the latest backup from [target]. A wrong passphrase, an
  /// altered file, another app's backup or a newer schema all fail before
  /// local data is touched.
  Future<RestoreOutcome> restore({
    required BackupTarget target,
    required String passphrase,
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _check(cancelToken);
    final sealed = await target.downloadLatest(
      onProgress: onProgress,
      cancelToken: cancelToken,
    );
    if (sealed == null) return const RestoreNothingFound();
    final manifest = sealed.manifest;
    final match = manifest.checkRestorable(
      expectedAppId: appId,
      supportedSchemaVersion: source.schemaVersion,
    );
    if (manifest.sizeBytes > limits.hardCapBytes) {
      throw BackupTooLargeException(manifest.sizeBytes, limits.hardCapBytes);
    }
    _check(cancelToken);

    onProgress?.call(const BackupProgress(BackupStage.decrypt));
    final plaintext = await cipher.open(backup: sealed, passphrase: passphrase);
    _check(cancelToken);

    await workDirectory.create(recursive: true);
    final file = File(
      '${workDirectory.path}${Platform.pathSeparator}'
      'restore-${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    final snapshot = BackupSnapshot(
      file: file,
      schemaVersion: manifest.schemaVersion,
    );
    try {
      await file.writeAsBytes(plaintext, flush: true);
      onProgress?.call(const BackupProgress(BackupStage.verify));
      _check(cancelToken);
      onProgress?.call(const BackupProgress(BackupStage.swap));
      await source.restore(snapshot);
    } finally {
      await snapshot.dispose();
    }
    await lastSync.write(LastSyncRecord.of(manifest));
    return RestoreCompleted(manifest, match);
  }

  static void _check(BackupCancelToken? token) {
    if (token?.isCancelled ?? false) throw const BackupCancelledException();
  }
}
