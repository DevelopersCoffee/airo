import 'dart:convert';
import 'dart:typed_data';

import 'backup_cipher.dart';
import 'backup_errors.dart';
import 'backup_manifest.dart';

/// File extension for single-file backups.
const String kBackupFileExtension = 'airobackup';

/// Media type used when a backup file is shared or saved.
const String kBackupFileMediaType = 'application/octet-stream';

/// One self-contained backup file: the clear manifest followed by the
/// ciphertext, so an exported or shared backup restores on its own.
///
/// Layout: 8-byte magic `AIROBAK` + version byte `0x01`, a 4-byte big-endian
/// manifest length, the manifest JSON (UTF-8), then the ciphertext.
abstract final class BackupFileCodec {
  static const List<int> magic = [0x41, 0x49, 0x52, 0x4F, 0x42, 0x41, 0x4B, 1];

  /// Bytes before the manifest JSON.
  static const int headerLength = 12;

  /// Upper bound on the manifest; anything larger is not ours.
  static const int maxManifestBytes = 64 * 1024;

  static Uint8List encode(SealedBackup backup) {
    final manifest = utf8.encode(backup.manifest.encode());
    final out = BytesBuilder(copy: false)
      ..add(magic)
      ..add(_uint32(manifest.length))
      ..add(manifest)
      ..add(backup.ciphertext);
    return out.takeBytes();
  }

  /// Length of the manifest JSON declared in [header] (the first
  /// [headerLength] bytes). Throws [NotABackupFileException] when the header
  /// is not ours.
  static int manifestLength(List<int> header) {
    if (header.length < headerLength) throw const NotABackupFileException();
    for (var i = 0; i < magic.length; i++) {
      if (header[i] != magic[i]) throw const NotABackupFileException();
    }
    final length = ByteData.sublistView(
      Uint8List.fromList(header.sublist(magic.length, headerLength)),
    ).getUint32(0);
    if (length == 0 || length > maxManifestBytes) {
      throw const NotABackupFileException();
    }
    return length;
  }

  /// Decodes the manifest only, from at least the header and manifest bytes.
  static BackupManifest decodeManifest(List<int> bytes) {
    final length = manifestLength(bytes);
    if (bytes.length < headerLength + length) {
      throw const NotABackupFileException();
    }
    return _manifest(bytes.sublist(headerLength, headerLength + length));
  }

  /// Decodes a whole backup file and checks the ciphertext against the
  /// manifest's size and SHA-256.
  static SealedBackup decode(Uint8List bytes) {
    final manifest = decodeManifest(bytes);
    final start = headerLength + manifestLength(bytes);
    final backup = SealedBackup(
      manifest: manifest,
      ciphertext: Uint8List.sublistView(bytes, start),
    );
    BackupCipher.verifyCiphertext(backup);
    return backup;
  }

  static BackupManifest _manifest(List<int> bytes) {
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      throw const NotABackupFileException();
    }
    return BackupManifest.decode(text);
  }

  static Uint8List _uint32(int value) =>
      (ByteData(4)..setUint32(0, value)).buffer.asUint8List();
}

/// A file name with no personal data: `<slug>-backup-<UTC stamp>.airobackup`.
String backupFileName(BackupManifest manifest) {
  final slug = manifest.appId
      .split('.')
      .last
      .replaceAll(RegExp('[^A-Za-z0-9_-]'), '');
  final t = manifest.createdAt.toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  final stamp =
      '${t.year}${two(t.month)}${two(t.day)}-'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  return '${slug.isEmpty ? 'app' : slug}-backup-$stamp.$kBackupFileExtension';
}
