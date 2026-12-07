import 'dart:io';

import 'package:core_workers/core_workers.dart';
import 'package:sqlite3/sqlite3.dart';

import 'backup_errors.dart';
import 'contracts.dart';

/// Suffix for the copy of the live database kept while a restore swaps in.
const String kPreRestoreSuffix = '.pre-restore';

/// The files SQLite may keep next to a database in WAL or rollback mode.
const List<String> _sidecarSuffixes = ['-wal', '-shm', '-journal'];

/// Snapshots and restores one SQLite database file (#2166).
///
/// Snapshots use `VACUUM INTO` on a separate read connection, so committed
/// WAL contents are included and the live database is never copied byte for
/// byte while open. Every snapshot is checked with `PRAGMA integrity_check`
/// before it is handed out, and again before it is swapped in.
///
/// Restore is an atomic swap: the live file and its sidecars move to
/// `*.pre-restore`, the snapshot moves into place, and the result is opened
/// and checked. Any failure puts the previous files back and throws
/// [RestoreRolledBackException]. The caller owns the live connection and
/// must close it in [closeDatabase] and reopen it in [reopenDatabase].
///
/// Not available on web: this library needs `dart:ffi` SQLite and `dart:io`.
/// Import it from `package:platform_local_backup/sqlite_snapshot_source.dart`
/// only on native code paths.
class SqliteSnapshotSource implements SnapshotSource {
  SqliteSnapshotSource({
    required this.databaseFile,
    required this.schemaVersion,
    this.closeDatabase,
    this.reopenDatabase,
    this.runOffMainIsolate = true,
  });

  /// The live database file.
  final File databaseFile;

  /// The schema version this app writes (Drift's `schemaVersion`, stored in
  /// `PRAGMA user_version`).
  @override
  final int schemaVersion;

  /// Closes every connection to [databaseFile] before the swap.
  final Future<void> Function()? closeDatabase;

  /// Reopens the app's connection after the swap or the rollback.
  final Future<void> Function()? reopenDatabase;

  /// Runs SQLite work through `runOffMain`. Tests may turn it off.
  final bool runOffMainIsolate;

  @override
  Future<BackupSnapshot> createSnapshot(Directory workDirectory) async {
    await workDirectory.create(recursive: true);
    final target = File(
      '${workDirectory.path}${Platform.pathSeparator}'
      'snapshot-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    final source = databaseFile.path;
    final targetPath = target.path;
    try {
      final version = await _run(
        () => _vacuumIntoAndVerify(source, targetPath),
        'local-backup-snapshot',
      );
      return BackupSnapshot(
        file: target,
        schemaVersion: version == 0 ? schemaVersion : version,
      );
    } catch (_) {
      if (await target.exists()) await target.delete();
      rethrow;
    }
  }

  @override
  Future<void> restore(BackupSnapshot snapshot) async {
    final snapshotPath = snapshot.file.path;
    final backupVersion = await _run(
      () => _verify(snapshotPath),
      'local-backup-verify',
    );
    if (backupVersion > schemaVersion) {
      throw NewerSchemaBackupException(backupVersion, schemaVersion);
    }

    await closeDatabase?.call();
    final live = databaseFile.path;
    final moved = <String>[];
    try {
      // Keep the current data until the new file is proven good.
      for (final suffix in ['', ..._sidecarSuffixes]) {
        final file = File('$live$suffix');
        if (await file.exists()) {
          final backup = '$live$suffix$kPreRestoreSuffix';
          await _deleteIfExists(backup);
          await file.rename(backup);
          moved.add(suffix);
        }
      }
      await _moveFile(snapshot.file, live);
      await _run(() => _verify(live), 'local-backup-verify-live');
    } catch (_) {
      await _rollBack(live, moved);
      await reopenDatabase?.call();
      throw const RestoreRolledBackException();
    }

    for (final suffix in moved) {
      await _deleteIfExists('$live$suffix$kPreRestoreSuffix');
    }
    await reopenDatabase?.call();
  }

  /// Puts back a `*.pre-restore` set left by a restore that was interrupted
  /// (for example the process died mid-swap). Call it before opening the
  /// database at app start. Returns true when it rolled anything back.
  Future<bool> recoverInterruptedRestore() async {
    final live = databaseFile.path;
    final pending = <String>[];
    for (final suffix in ['', ..._sidecarSuffixes]) {
      if (await File('$live$suffix$kPreRestoreSuffix').exists()) {
        pending.add(suffix);
      }
    }
    if (pending.isEmpty) return false;
    await _rollBack(live, pending);
    return true;
  }

  Future<void> _rollBack(String live, List<String> moved) async {
    for (final suffix in ['', ..._sidecarSuffixes]) {
      if (!moved.contains(suffix)) await _deleteIfExists('$live$suffix');
    }
    for (final suffix in moved) {
      await _deleteIfExists('$live$suffix');
      await File('$live$suffix$kPreRestoreSuffix').rename('$live$suffix');
    }
  }

  Future<T> _run<T>(T Function() work, String name) =>
      runOffMainIsolate ? runOffMain(work, debugName: name) : Future.sync(work);
}

Future<void> _deleteIfExists(String path) async {
  final file = File(path);
  if (await file.exists()) await file.delete();
}

/// Renames when possible; copies across file systems.
Future<void> _moveFile(File from, String to) async {
  try {
    await from.rename(to);
  } on FileSystemException {
    await from.copy(to);
    await from.delete();
  }
}

int _vacuumIntoAndVerify(String source, String target) {
  final db = sqlite3.open(source, mode: OpenMode.readOnly);
  try {
    db.execute('VACUUM INTO ?', [target]);
  } finally {
    db.close();
  }
  return _verify(target);
}

/// Runs `integrity_check` and returns `user_version`.
int _verify(String path) {
  if (!File(path).existsSync()) throw const SnapshotCorruptException();
  Database? db;
  try {
    db = sqlite3.open(path, mode: OpenMode.readOnly);
    final rows = db.select('PRAGMA integrity_check');
    final ok = rows.length == 1 && rows.first.values.first.toString() == 'ok';
    if (!ok) throw const SnapshotCorruptException();
    return db.select('PRAGMA user_version').first.values.first as int;
  } on SqliteException {
    throw const SnapshotCorruptException();
  } finally {
    db?.close();
  }
}
