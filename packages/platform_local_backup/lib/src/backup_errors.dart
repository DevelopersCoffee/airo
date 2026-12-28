/// Base type for every failure this library reports.
///
/// Messages are fixed, user-safe strings: they never carry file contents,
/// keys, tokens, paths or remote file ids.
sealed class LocalBackupException implements Exception {
  const LocalBackupException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The passphrase or recovery key did not open the backup, or the backup or
/// its manifest was modified. Local data is untouched.
final class BackupKeyRejectedException extends LocalBackupException {
  const BackupKeyRejectedException()
    : super('The passphrase is wrong or the backup was modified.');
}

/// The passphrase does not meet the minimum the library accepts.
final class WeakPassphraseException extends LocalBackupException {
  const WeakPassphraseException(int minimumLength)
    : super('Use a passphrase with at least $minimumLength characters.');
}

/// The manifest is missing fields, has the wrong types, or uses an unknown
/// format or algorithm.
final class InvalidManifestException extends LocalBackupException {
  const InvalidManifestException(super.message);
}

/// The ciphertext does not match the manifest's size or SHA-256.
final class BackupIntegrityException extends LocalBackupException {
  const BackupIntegrityException(super.message);
}

/// The backup belongs to a different app.
final class ForeignBackupException extends LocalBackupException {
  const ForeignBackupException()
    : super('This backup was made by a different app.');
}

/// The backup was written by a newer schema than this app supports.
final class NewerSchemaBackupException extends LocalBackupException {
  const NewerSchemaBackupException(this.backupSchema, this.supportedSchema)
    : super('This backup needs a newer version of the app.');

  final int backupSchema;
  final int supportedSchema;
}

/// The backup exceeds the app's hard size cap.
final class BackupTooLargeException extends LocalBackupException {
  const BackupTooLargeException(this.sizeBytes, this.hardCapBytes)
    : super('This backup is larger than the app allows.');

  final int sizeBytes;
  final int hardCapBytes;
}

/// A snapshot failed SQLite's `integrity_check` or is not a database.
final class SnapshotCorruptException extends LocalBackupException {
  const SnapshotCorruptException()
    : super('The backup data is damaged and cannot be used.');
}

/// Swapping a restored snapshot in failed. The previous data was put back.
final class RestoreRolledBackException extends LocalBackupException {
  const RestoreRolledBackException()
    : super('Restore failed. Your previous data was kept.');
}

/// The user cancelled, or dismissed the share sheet or save dialog. Nothing
/// was written or restored.
final class BackupCancelledException extends LocalBackupException {
  const BackupCancelledException() : super('Backup was cancelled.');
}

/// A file is not a backup this library wrote.
final class NotABackupFileException extends LocalBackupException {
  const NotABackupFileException() : super('This file is not a backup.');
}

/// The cloud account sign-in expired or lacks the needed scope. Sign in
/// again; local data is untouched.
final class BackupAuthException extends LocalBackupException {
  const BackupAuthException()
    : super('Sign in again to reach your backup storage.');
}

/// The backup storage could not be reached or refused the request. Nothing
/// was lost; try again later.
final class BackupTransportException extends LocalBackupException {
  const BackupTransportException(this.statusCode)
    : super('Your backup storage could not be reached. Try again later.');

  /// HTTP status, or null for a network failure.
  final int? statusCode;
}
