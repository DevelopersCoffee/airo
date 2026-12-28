import 'dart:io';
import 'dart:typed_data';

import 'backup_cipher.dart';
import 'backup_manifest.dart';

/// Stages reported through [BackupProgress].
enum BackupStage { snapshot, verify, encrypt, upload, download, decrypt, swap }

/// Progress for one stage; [fraction] is null when the stage cannot measure it.
class BackupProgress {
  const BackupProgress(this.stage, {this.fraction});

  final BackupStage stage;
  final double? fraction;
}

typedef BackupProgressCallback = void Function(BackupProgress progress);

/// Cooperative cancellation for uploads and restores.
class BackupCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;
}

/// A consistent, self-contained snapshot file in app-private storage.
class BackupSnapshot {
  const BackupSnapshot({
    required this.file,
    required this.schemaVersion,
    this.fileKey,
  });

  final File file;
  final int schemaVersion;

  /// For an encrypted (SQLCipher) snapshot: the random one-off 32-byte key
  /// [file] is encrypted with. It travels only inside the sealed backup and
  /// is never the device's at-rest key. Null for a plain snapshot.
  final Uint8List? fileKey;

  Future<void> dispose() async {
    if (await file.exists()) await file.delete();
  }
}

/// Produces snapshots of an app's data and restores them in place.
///
/// Implementations must never include device-bound secrets, and must never
/// copy a live SQLite file without its WAL contents (use the online backup
/// API or `VACUUM INTO`).
abstract interface class SnapshotSource {
  /// The app's current data schema version.
  int get schemaVersion;

  /// Writes a consistent snapshot into [workDirectory] and verifies it.
  Future<BackupSnapshot> createSnapshot(Directory workDirectory);

  /// Verifies [snapshot] and swaps it in atomically, rolling back to the
  /// previous data on any failure.
  Future<void> restore(BackupSnapshot snapshot);
}

/// Stores and fetches sealed snapshots somewhere the user controls.
abstract interface class BackupTarget {
  /// The latest remote manifest, or null when there is none. Must not need
  /// the passphrase.
  Future<BackupManifest?> readLatestManifest();

  /// Stores [backup]. Must leave the previous snapshot intact until the new
  /// one is confirmed.
  Future<void> upload(
    SealedBackup backup, {
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  });

  /// Fetches the latest snapshot, or null when there is none.
  Future<SealedBackup?> downloadLatest({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  });
}
