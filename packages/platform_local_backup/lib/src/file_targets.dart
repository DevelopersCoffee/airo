import 'dart:io';
import 'dart:typed_data';

import 'package:core_workers/core_workers.dart';

import 'backup_cipher.dart';
import 'backup_errors.dart';
import 'backup_file_codec.dart';
import 'backup_manifest.dart';
import 'contracts.dart';

const String _partialSuffix = '.partial';

/// Keeps backups as `.airobackup` files in a directory the app owns, such as
/// app-private storage or a folder the user picked (#2166).
///
/// A new backup is written to `*.partial`, flushed, then renamed into place,
/// so the previous backup stays intact until the new one is complete. After
/// that, only the newest [keep] backups are kept.
class LocalDirectoryTarget implements BackupTarget {
  LocalDirectoryTarget(this.directory, {this.keep = 2})
    : assert(keep >= 1, 'keep at least one backup');

  final Directory directory;

  /// How many backups to keep, newest first.
  final int keep;

  @override
  Future<BackupManifest?> readLatestManifest() async {
    for (final file in await _backups()) {
      try {
        return await _readManifest(file);
      } on LocalBackupException {
        continue; // Skip a damaged file and fall back to an older one.
      }
    }
    return null;
  }

  @override
  Future<void> upload(
    SealedBackup backup, {
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    await directory.create(recursive: true);
    await _deletePartials();
    onProgress?.call(const BackupProgress(BackupStage.upload, fraction: 0));

    final name = backupFileName(backup.manifest);
    final target = File(_path(name));
    final partial = File('${target.path}$_partialSuffix');
    final bytes = await runOffMain(
      () => BackupFileCodec.encode(backup),
      debugName: 'local-backup-encode-file',
    );
    try {
      await partial.writeAsBytes(bytes, flush: true);
      _throwIfCancelled(cancelToken);
      await partial.rename(target.path);
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
    onProgress?.call(const BackupProgress(BackupStage.upload, fraction: 1));

    final all = await _backups();
    for (final old in all.skip(keep)) {
      if (old.path != target.path) await old.delete();
    }
  }

  @override
  Future<SealedBackup?> downloadLatest({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final files = await _backups();
    if (files.isEmpty) return null;
    onProgress?.call(const BackupProgress(BackupStage.download, fraction: 0));
    LocalBackupException? lastError;
    for (final file in files) {
      final bytes = await file.readAsBytes();
      _throwIfCancelled(cancelToken);
      try {
        final backup = await runOffMain(
          () => BackupFileCodec.decode(bytes),
          debugName: 'local-backup-decode-file',
        );
        onProgress?.call(
          const BackupProgress(BackupStage.download, fraction: 1),
        );
        return backup;
      } on LocalBackupException catch (error) {
        lastError = error; // Fall back to the next-newest intact backup.
      }
    }
    throw lastError!;
  }

  /// Backup files, newest first. Names carry a sortable UTC stamp.
  Future<List<File>> _backups() async {
    if (!await directory.exists()) return const [];
    final files = <File>[
      await for (final entity in directory.list(followLinks: false))
        if (entity is File && entity.path.endsWith('.$kBackupFileExtension'))
          entity,
    ];
    files.sort((a, b) => _name(b).compareTo(_name(a)));
    return files;
  }

  Future<void> _deletePartials() async {
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith(_partialSuffix)) {
        await entity.delete();
      }
    }
  }

  String _path(String name) =>
      '${directory.path}${Platform.pathSeparator}$name';

  static String _name(File file) => file.uri.pathSegments.last;
}

/// Reads only the header and manifest, never the ciphertext.
Future<BackupManifest> _readManifest(File file) async {
  final handle = await file.open();
  try {
    final header = await handle.read(BackupFileCodec.headerLength);
    final length = BackupFileCodec.manifestLength(header);
    final manifest = await handle.read(length);
    return BackupFileCodec.decodeManifest([...header, ...manifest]);
  } finally {
    await handle.close();
  }
}

void _throwIfCancelled(BackupCancelToken? token) {
  if (token?.isCancelled ?? false) throw const BackupCancelledException();
}

/// Hands a backup file to the platform: a share sheet, a save dialog, or
/// another app. Returns false when the user dismissed it.
typedef BackupFileExporter =
    Future<bool> Function(String fileName, String mediaType, Uint8List bytes);

/// Lets the user pick a backup file. Returns null when they cancelled.
typedef BackupFilePicker = Future<Uint8List?> Function();

/// Export and import through the share sheet or the system file dialogs
/// (#2166).
///
/// Plugin-free: the app passes [export] and [pick] (for example built on
/// `share_plus` and `file_picker`, as `PlatformBackupDocumentGateway` in
/// `feature_iptv` does), so this library adds no plugin to any flavor.
///
/// Export is one-way, so [readLatestManifest] is always null and the
/// conflict rule does not apply.
class DocumentBackupTarget implements BackupTarget {
  const DocumentBackupTarget({required this.export, this.pick});

  final BackupFileExporter export;
  final BackupFilePicker? pick;

  @override
  Future<BackupManifest?> readLatestManifest() async => null;

  @override
  Future<void> upload(
    SealedBackup backup, {
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final bytes = await runOffMain(
      () => BackupFileCodec.encode(backup),
      debugName: 'local-backup-encode-file',
    );
    _throwIfCancelled(cancelToken);
    onProgress?.call(const BackupProgress(BackupStage.upload));
    final sent = await export(
      backupFileName(backup.manifest),
      kBackupFileMediaType,
      bytes,
    );
    if (!sent) throw const BackupCancelledException();
    onProgress?.call(const BackupProgress(BackupStage.upload, fraction: 1));
  }

  /// Asks the user for a file. Null when this target cannot import;
  /// [BackupCancelledException] when the user cancelled.
  @override
  Future<SealedBackup?> downloadLatest({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final picker = pick;
    if (picker == null) return null;
    _throwIfCancelled(cancelToken);
    final bytes = await picker();
    if (bytes == null) throw const BackupCancelledException();
    _throwIfCancelled(cancelToken);
    onProgress?.call(const BackupProgress(BackupStage.download));
    final backup = await runOffMain(
      () => BackupFileCodec.decode(bytes),
      debugName: 'local-backup-decode-file',
    );
    onProgress?.call(const BackupProgress(BackupStage.download, fraction: 1));
    return backup;
  }
}
