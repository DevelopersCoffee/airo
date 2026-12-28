import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_workers/core_workers.dart';

import 'backup_cipher.dart';
import 'backup_errors.dart';
import 'backup_file_codec.dart';
import 'backup_manifest.dart';
import 'contracts.dart';

/// The only OAuth scope this target needs: a hidden, per-app folder in the
/// user's own Drive. It cannot see any other file.
const String kDriveAppDataScope =
    'https://www.googleapis.com/auth/drive.appdata';

/// A minimal HTTP response for [DriveHttp].
class DriveHttpResponse {
  const DriveHttpResponse(
    this.statusCode,
    this.body, {
    this.headers = const {},
  });

  final int statusCode;

  /// Lower-case header names.
  final Map<String, String> headers;
  final Uint8List body;
}

/// The HTTP calls [GoogleDriveAppDataTarget] makes. Injected so tests run
/// against a fake and apps can route through their own client.
abstract interface class DriveHttp {
  Future<DriveHttpResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers,
    List<int>? body,
  });
}

/// [DriveHttp] over `dart:io`'s [HttpClient]; adds no dependency.
class IoDriveHttp implements DriveHttp {
  IoDriveHttp([HttpClient? client]) : _client = client ?? HttpClient();

  final HttpClient _client;

  @override
  Future<DriveHttpResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    final request = await _client.openUrl(method, url);
    headers.forEach(request.headers.set);
    if (body != null) {
      request.contentLength = body.length;
      request.add(body);
    }
    final response = await request.close();
    final bytes = BytesBuilder(copy: false);
    await response.forEach(bytes.add);
    final out = <String, String>{};
    response.headers.forEach((name, values) {
      out[name.toLowerCase()] = values.join(',');
    });
    return DriveHttpResponse(
      response.statusCode,
      bytes.takeBytes(),
      headers: out,
    );
  }
}

/// Stores backups in the user's own Google Drive `appDataFolder` (#2166).
///
/// - Scope: [kDriveAppDataScope] only. The app supplies [accessToken] from
///   its sign-in (for example `google_sign_in`); this class never sees a
///   refresh token or password.
/// - Each backup is one `.airobackup` file, so the clear manifest is read
///   with a ranged download of the first bytes, without the passphrase.
/// - Upload is resumable in [chunkSize] pieces, checks [BackupCancelToken]
///   between pieces, and only after the new file is confirmed deletes older
///   backups beyond [keep].
/// - Errors are [BackupAuthException] (401/403) or
///   [BackupTransportException]; neither carries file ids or tokens.
class GoogleDriveAppDataTarget implements BackupTarget {
  GoogleDriveAppDataTarget({
    required this.accessToken,
    DriveHttp? http,
    this.keep = 2,
    this.chunkSize = 8 * _chunkUnit,
  }) : http = http ?? IoDriveHttp(),
       assert(keep >= 1, 'keep at least one backup'),
       assert(
         chunkSize > 0 && chunkSize % _chunkUnit == 0,
         'Drive needs chunks in multiples of 256 KiB',
       );

  /// Returns a current OAuth access token with [kDriveAppDataScope].
  final Future<String> Function() accessToken;
  final DriveHttp http;
  final int keep;
  final int chunkSize;

  static const int _chunkUnit = 256 * 1024;
  static final Uri _api = Uri.parse('https://www.googleapis.com/drive/v3/');
  static final Uri _upload = Uri.parse(
    'https://www.googleapis.com/upload/drive/v3/files',
  );

  @override
  Future<BackupManifest?> readLatestManifest() async {
    for (final file in await _listBackups()) {
      final head = await _request(
        'GET',
        _fileUri(file.id, media: true),
        headers: {
          'range':
              'bytes=0-'
              '${BackupFileCodec.headerLength + BackupFileCodec.maxManifestBytes - 1}',
        },
        ok: const {200, 206},
      );
      try {
        return BackupFileCodec.decodeManifest(head.body);
      } on LocalBackupException {
        continue;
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
    final bytes = await runOffMain(
      () => BackupFileCodec.encode(backup),
      debugName: 'local-backup-encode-file',
    );
    final start = await _request(
      'POST',
      _upload.replace(
        queryParameters: {'uploadType': 'resumable', 'fields': 'id'},
      ),
      headers: {
        'content-type': 'application/json; charset=UTF-8',
        'x-upload-content-type': kBackupFileMediaType,
        'x-upload-content-length': '${bytes.length}',
      },
      body: utf8.encode(
        jsonEncode({
          'name': backupFileName(backup.manifest),
          'parents': ['appDataFolder'],
        }),
      ),
    );
    final session = start.headers['location'];
    if (session == null) throw BackupTransportException(start.statusCode);
    final sessionUri = Uri.parse(session);

    var offset = 0;
    String? newId;
    onProgress?.call(const BackupProgress(BackupStage.upload, fraction: 0));
    while (newId == null) {
      if (cancelToken?.isCancelled ?? false) {
        await _abandon(sessionUri);
        throw const BackupCancelledException();
      }
      final end = math.min(offset + chunkSize, bytes.length);
      final response = await _request(
        'PUT',
        sessionUri,
        headers: {
          'content-range': bytes.isEmpty
              ? 'bytes */0'
              : 'bytes $offset-${end - 1}/${bytes.length}',
        },
        body: Uint8List.sublistView(bytes, offset, end),
        ok: const {200, 201, 308},
      );
      if (response.statusCode == 308) {
        offset = _confirmedBytes(response.headers['range']);
      } else {
        newId = _jsonId(response.body);
        offset = bytes.length;
      }
      onProgress?.call(
        BackupProgress(
          BackupStage.upload,
          fraction: bytes.isEmpty ? 1 : offset / bytes.length,
        ),
      );
    }

    // The new backup is confirmed; only now remove older ones.
    final all = await _listBackups();
    for (final old in all.where((f) => f.id != newId).skip(keep - 1)) {
      await _request('DELETE', _fileUri(old.id), ok: const {204, 200, 404});
    }
  }

  @override
  Future<SealedBackup?> downloadLatest({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    _throwIfCancelled(cancelToken);
    final files = await _listBackups();
    if (files.isEmpty) return null;
    onProgress?.call(const BackupProgress(BackupStage.download, fraction: 0));
    LocalBackupException? lastError;
    for (final file in files) {
      final response = await _request('GET', _fileUri(file.id, media: true));
      _throwIfCancelled(cancelToken);
      try {
        final backup = await runOffMain(
          () => BackupFileCodec.decode(response.body),
          debugName: 'local-backup-decode-file',
        );
        onProgress?.call(
          const BackupProgress(BackupStage.download, fraction: 1),
        );
        return backup;
      } on LocalBackupException catch (error) {
        lastError = error;
      }
    }
    throw lastError!;
  }

  /// Backups in appDataFolder, newest first.
  Future<List<_DriveFile>> _listBackups() async {
    final files = <_DriveFile>[];
    String? pageToken;
    do {
      final response = await _request(
        'GET',
        _api
            .resolve('files')
            .replace(
              queryParameters: {
                'spaces': 'appDataFolder',
                'q':
                    "name contains '.$kBackupFileExtension' and trashed = false",
                'orderBy': 'name desc',
                'fields': 'nextPageToken,files(id,name)',
                'pageSize': '100',
                'pageToken': ?pageToken,
              },
            ),
      );
      final json = _decodeJson(response.body);
      for (final entry in (json['files'] as List? ?? const [])) {
        if (entry is Map &&
            entry['id'] is String &&
            entry['name'] is String &&
            (entry['name'] as String).endsWith('.$kBackupFileExtension')) {
          files.add(_DriveFile(entry['id'] as String, entry['name'] as String));
        }
      }
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null);
    // Names carry a sortable UTC stamp; don't rely on server ordering alone.
    files.sort((a, b) => b.name.compareTo(a.name));
    return files;
  }

  Uri _fileUri(String id, {bool media = false}) => _api
      .resolve('files/${Uri.encodeComponent(id)}')
      .replace(queryParameters: media ? const {'alt': 'media'} : null);

  Future<void> _abandon(Uri session) async {
    try {
      await http.send(
        'DELETE',
        session,
        headers: {'authorization': 'Bearer ${await accessToken()}'},
      );
    } catch (_) {
      // Best effort: an unfinished session expires on its own.
    }
  }

  Future<DriveHttpResponse> _request(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
    Set<int> ok = const {200},
  }) async {
    final DriveHttpResponse response;
    try {
      response = await http.send(
        method,
        url,
        headers: {...headers, 'authorization': 'Bearer ${await accessToken()}'},
        body: body,
      );
    } on LocalBackupException {
      rethrow;
    } catch (_) {
      throw const BackupTransportException(null);
    }
    if (ok.contains(response.statusCode)) return response;
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const BackupAuthException();
    }
    throw BackupTransportException(response.statusCode);
  }
}

class _DriveFile {
  const _DriveFile(this.id, this.name);

  final String id;
  final String name;
}

void _throwIfCancelled(BackupCancelToken? token) {
  if (token?.isCancelled ?? false) throw const BackupCancelledException();
}

/// Bytes Drive has confirmed, from a 308 `Range: bytes=0-N` header.
int _confirmedBytes(String? range) {
  if (range == null) return 0;
  final match = RegExp(r'bytes=0-(\d+)').firstMatch(range);
  return match == null ? 0 : int.parse(match.group(1)!) + 1;
}

Map<String, Object?> _decodeJson(List<int> body) {
  try {
    final json = jsonDecode(utf8.decode(body));
    if (json is Map<String, Object?>) return json;
  } on FormatException {
    // Fall through.
  }
  throw const BackupTransportException(null);
}

String _jsonId(List<int> body) {
  final id = _decodeJson(body)['id'];
  if (id is String) return id;
  throw const BackupTransportException(null);
}
