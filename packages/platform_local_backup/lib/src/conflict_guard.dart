import 'backup_manifest.dart';

/// The last snapshot this install wrote or restored, persisted by the app.
class LastSyncRecord {
  const LastSyncRecord({required this.createdAt, required this.sha256});

  final DateTime createdAt;
  final String sha256;

  factory LastSyncRecord.of(BackupManifest manifest) =>
      LastSyncRecord(createdAt: manifest.createdAt, sha256: manifest.sha256);

  Map<String, Object?> toJson() => {
    'created_at': createdAt.toUtc().toIso8601String(),
    'sha256': sha256,
  };

  static LastSyncRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final createdAt = DateTime.tryParse('${json['created_at']}');
    final sha = json['sha256'];
    if (createdAt == null || sha is! String) return null;
    return LastSyncRecord(createdAt: createdAt.toUtc(), sha256: sha);
  }
}

/// Outcome of [checkUpload].
sealed class UploadDecision {
  const UploadDecision();
}

/// Safe to upload: no remote snapshot, or it is the one this device knows.
final class UploadAllowed extends UploadDecision {
  const UploadAllowed();
}

/// The remote holds a snapshot this device has not seen, probably from
/// another device. Show both timestamps and device labels and ask before
/// overwriting it.
final class UploadNeedsConfirmation extends UploadDecision {
  const UploadNeedsConfirmation({required this.remote, required this.local});

  final BackupManifest remote;
  final BackupManifest local;
}

/// Single-active-device conflict rule (#2166): refuse to overwrite a remote
/// snapshot that is newer than the last one this device wrote or restored.
///
/// Multi-device merge is out of scope for v1.
UploadDecision checkUpload({
  required BackupManifest local,
  required BackupManifest? remote,
  required LastSyncRecord? lastSync,
}) {
  if (remote == null) return const UploadAllowed();
  if (lastSync != null && remote.sha256 == lastSync.sha256) {
    return const UploadAllowed();
  }
  final remoteIsNewer =
      lastSync == null || remote.createdAt.isAfter(lastSync.createdAt);
  return remoteIsNewer
      ? UploadNeedsConfirmation(remote: remote, local: local)
      : const UploadAllowed();
}
