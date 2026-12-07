import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';

/// In-memory Drive v3 appDataFolder with resumable uploads.
class FakeDrive implements DriveHttp {
  final Map<String, ({String name, Uint8List bytes})> files = {};
  final Map<String, ({String name, int total, BytesBuilder data})> sessions =
      {};
  final List<String> log = [];
  final Set<String> seenTokens = {};
  var _next = 0;

  /// Status to force on the next request, once.
  int? failNext;

  /// Pretend Drive kept only this many bytes of the next chunk.
  int? shortAcceptNext;

  @override
  Future<DriveHttpResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) async {
    seenTokens.add(headers['authorization'] ?? '');
    log.add('$method ${url.path}');
    final forced = failNext;
    if (forced != null) {
      failNext = null;
      return DriveHttpResponse(forced, Uint8List(0));
    }
    if (url.host == 'upload.example') {
      return _chunk(method, url, headers, body);
    }
    if (method == 'POST' && url.path == '/upload/drive/v3/files') {
      expect(url.queryParameters['uploadType'], 'resumable');
      final meta = jsonDecode(utf8.decode(body!)) as Map;
      expect(meta['parents'], ['appDataFolder']);
      final id = 's${_next++}';
      sessions[id] = (
        name: meta['name'] as String,
        total: int.parse(headers['x-upload-content-length']!),
        data: BytesBuilder(),
      );
      return DriveHttpResponse(
        200,
        Uint8List(0),
        headers: {'location': 'https://upload.example/session/$id'},
      );
    }
    if (method == 'GET' && url.path == '/drive/v3/files') {
      expect(url.queryParameters['spaces'], 'appDataFolder');
      final list = [
        for (final e in files.entries) {'id': e.key, 'name': e.value.name},
      ];
      return _json(200, {'files': list});
    }
    final id = Uri.decodeComponent(url.pathSegments.last);
    final file = files[id];
    if (method == 'DELETE') {
      files.remove(id);
      return DriveHttpResponse(file == null ? 404 : 204, Uint8List(0));
    }
    if (method == 'GET' && file != null) {
      expect(url.queryParameters['alt'], 'media');
      final range = headers['range'];
      if (range != null) {
        final end = int.parse(range.split('-').last);
        final bytes = file.bytes;
        return DriveHttpResponse(
          206,
          Uint8List.sublistView(
            bytes,
            0,
            end + 1 > bytes.length ? bytes.length : end + 1,
          ),
        );
      }
      return DriveHttpResponse(200, file.bytes);
    }
    return DriveHttpResponse(404, Uint8List(0));
  }

  DriveHttpResponse _chunk(
    String method,
    Uri url,
    Map<String, String> headers,
    List<int>? body,
  ) {
    final id = url.pathSegments.last;
    if (method == 'DELETE') {
      sessions.remove(id);
      return DriveHttpResponse(499, Uint8List(0));
    }
    final session = sessions[id]!;
    final match = RegExp(
      r'bytes (\d+)-(\d+)/(\d+)',
    ).firstMatch(headers['content-range']!)!;
    expect(int.parse(match.group(1)!), session.data.length);
    var chunk = body!;
    final short = shortAcceptNext;
    if (short != null) {
      shortAcceptNext = null;
      chunk = chunk.sublist(0, short);
    }
    session.data.add(chunk);
    if (session.data.length < session.total) {
      return DriveHttpResponse(
        308,
        Uint8List(0),
        headers: {'range': 'bytes=0-${session.data.length - 1}'},
      );
    }
    final fileId = 'f${_next++}';
    files[fileId] = (name: session.name, bytes: session.data.takeBytes());
    sessions.remove(id);
    return _json(200, {'id': fileId});
  }

  DriveHttpResponse _json(int status, Object json) => DriveHttpResponse(
    status,
    Uint8List.fromList(utf8.encode(jsonEncode(json))),
  );
}

void main() {
  final cipher = BackupCipher.insecureForTesting();
  const passphrase = 'correct horse battery staple';
  late FakeDrive drive;

  // Large enough to need several 256 KiB chunks.
  final body = 'x' * (700 * 1024);

  Future<SealedBackup> sealAt(int day, [String? text]) => cipher.seal(
    plaintext: utf8.encode(text ?? '$day:$body'),
    passphrase: passphrase,
    identity: BackupIdentity(
      appId: 'com.developerscoffee.airo',
      schemaVersion: 4,
      deviceId: 'install-1',
      createdAt: DateTime.utc(2026, 12, day),
    ),
  );

  GoogleDriveAppDataTarget target({int keep = 2}) => GoogleDriveAppDataTarget(
    accessToken: () async => 'token-1',
    http: drive,
    keep: keep,
    chunkSize: 256 * 1024,
  );

  setUp(() => drive = FakeDrive());

  test('requests only the appdata scope constant', () {
    expect(kDriveAppDataScope, 'https://www.googleapis.com/auth/drive.appdata');
  });

  test('empty appDataFolder has no manifest and nothing to restore', () async {
    expect(await target().readLatestManifest(), isNull);
    expect(await target().downloadLatest(), isNull);
  });

  test('resumable upload in chunks, then restore round-trips', () async {
    final progress = <double?>[];
    final sealed = await sealAt(1);
    await target().upload(sealed, onProgress: (p) => progress.add(p.fraction));

    expect(drive.files, hasLength(1));
    expect(
      drive.files.values.single.name,
      'airo-backup-20261201-000000.airobackup',
    );
    expect(progress.first, 0);
    expect(progress.last, 1);
    expect(progress.length, greaterThan(3));
    expect(drive.seenTokens, {'Bearer token-1'});

    final restored = await target().downloadLatest();
    final opened = await cipher.open(backup: restored!, passphrase: passphrase);
    expect(utf8.decode(opened), '1:$body');
  });

  test(
    'a 308 that kept fewer bytes resumes from the confirmed offset',
    () async {
      drive.shortAcceptNext = 1000;
      await target().upload(await sealAt(1));
      final restored = await target().downloadLatest();
      expect(restored!.manifest.createdAt, DateTime.utc(2026, 12, 1));
    },
  );

  test(
    'manifest is read with a ranged request, without the passphrase',
    () async {
      await target().upload(await sealAt(3));
      drive.log.clear();
      final manifest = await target().readLatestManifest();
      expect(manifest!.createdAt, DateTime.utc(2026, 12, 3));
      expect(
        drive.log.where((l) => l.startsWith('GET /drive/v3/files/')),
        hasLength(1),
      );
    },
  );

  test('keeps the newest two and deletes older only after upload', () async {
    for (final day in [1, 2, 3]) {
      await target().upload(await sealAt(day, 'day $day'));
    }
    final names = drive.files.values.map((f) => f.name).toList()..sort();
    expect(names, [
      'airo-backup-20261202-000000.airobackup',
      'airo-backup-20261203-000000.airobackup',
    ]);
    final upload = drive.log.lastIndexWhere((l) => l.startsWith('PUT'));
    final delete = drive.log.indexWhere((l) => l.startsWith('DELETE'));
    expect(delete, greaterThan(0));
    expect(
      drive.log.lastIndexWhere((l) => l.startsWith('DELETE')),
      greaterThan(upload),
    );
  });

  test('cancel stops between chunks and leaves the old backup', () async {
    await target().upload(await sealAt(1, 'old'));
    final token = BackupCancelToken();
    await expectLater(
      target().upload(
        await sealAt(2),
        cancelToken: token,
        onProgress: (p) {
          if ((p.fraction ?? 0) > 0) token.cancel();
        },
      ),
      throwsA(isA<BackupCancelledException>()),
    );
    expect(
      drive.files.values.single.name,
      'airo-backup-20261201-000000.airobackup',
    );
    expect(drive.sessions, isEmpty);
  });

  test(
    '401 is an auth error, 500 a transport error, with no ids leaked',
    () async {
      drive.failNext = 401;
      await expectLater(
        target().readLatestManifest(),
        throwsA(isA<BackupAuthException>()),
      );
      await target().upload(await sealAt(1, 'one'));
      drive.failNext = 503;
      await expectLater(
        target().downloadLatest(),
        throwsA(
          isA<BackupTransportException>()
              .having((e) => e.statusCode, 'status', 503)
              .having((e) => e.message.contains('f0'), 'no id', isFalse),
        ),
      );
    },
  );

  test('a network failure becomes a transport error', () async {
    final failing = GoogleDriveAppDataTarget(
      accessToken: () async => 't',
      http: _Throwing(),
    );
    await expectLater(
      failing.readLatestManifest(),
      throwsA(isA<BackupTransportException>()),
    );
  });
}

class _Throwing implements DriveHttp {
  @override
  Future<DriveHttpResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) => throw StateError('offline');
}
