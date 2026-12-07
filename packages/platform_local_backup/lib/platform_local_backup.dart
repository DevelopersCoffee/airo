/// Offline-first, user-owned backup and restore (#2166).
///
/// Pipeline: snapshot -> verify -> encrypt (client-side) -> manifest ->
/// upload. Restore runs in reverse: download -> decrypt -> verify -> atomic
/// swap. No DevelopersCoffee server is in either path.
library;

export 'src/backup_cipher.dart';
export 'src/backup_errors.dart';
export 'src/backup_file_codec.dart';
export 'src/backup_manifest.dart';
export 'src/conflict_guard.dart';
export 'src/contracts.dart';
export 'src/file_targets.dart';
export 'src/google_drive_target.dart';
export 'src/local_backup_service.dart';
