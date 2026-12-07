import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';

void main() {
  final cipher = BackupCipher.insecureForTesting();
  const passphrase = 'correct horse battery staple';

  Future<SealedBackup> sealAt(DateTime at, String body) => cipher.seal(
    plaintext: utf8.encode(body),
    passphrase: passphrase,
    identity: BackupIdentity(
      appId: 'com.developerscoffee.airo',
      schemaVersion: 4,
      deviceId: 'install-1',
      createdAt: at,
    ),
  );

  Future<String> openBody(SealedBackup backup) async =>
      utf8.decode(await cipher.open(backup: backup, passphrase: passphrase));

  group('BackupFileCodec', () {
    test('round-trips and names the file without personal data', () async {
      final sealed = await sealAt(DateTime.utc(2026, 12, 7, 5, 4, 3), 'a');
      final bytes = BackupFileCodec.encode(sealed);
      final decoded = BackupFileCodec.decode(bytes);

      expect(decoded.manifest.toJson(), sealed.manifest.toJson());
      expect(await openBody(decoded), 'a');
      expect(
        BackupFileCodec.decodeManifest(bytes).sha256,
        sealed.manifest.sha256,
      );
      expect(
        backupFileName(sealed.manifest),
        'airo-backup-20261207-050403.airobackup',
      );
    });

    test('rejects foreign, truncated and altered files', () async {
      final bytes = BackupFileCodec.encode(
        await sealAt(DateTime.utc(2026), 'b'),
      );

      expect(
        () => BackupFileCodec.decode(Uint8List.fromList(utf8.encode('{}'))),
        throwsA(isA<NotABackupFileException>()),
      );
      expect(
        () => BackupFileCodec.decode(Uint8List.sublistView(bytes, 0, 20)),
        throwsA(isA<NotABackupFileException>()),
      );
      expect(
        () => BackupFileCodec.decode(
          Uint8List.sublistView(bytes, 0, bytes.length - 1),
        ),
        throwsA(isA<BackupIntegrityException>()),
      );
      final flipped = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 1;
      expect(
        () => BackupFileCodec.decode(flipped),
        throwsA(isA<BackupIntegrityException>()),
      );
      final huge = Uint8List.fromList(bytes)
        ..setRange(8, 12, [0x7F, 0xFF, 0xFF, 0xFF]);
      expect(
        () => BackupFileCodec.decode(huge),
        throwsA(isA<NotABackupFileException>()),
      );
    });
  });

  group('LocalDirectoryTarget', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('local_backup_target_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    List<String> names() =>
        dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

    test('empty directory has no manifest and nothing to download', () async {
      final target = LocalDirectoryTarget(Directory('${dir.path}/missing'));
      expect(await target.readLatestManifest(), isNull);
      expect(await target.downloadLatest(), isNull);
    });

    test('keeps the newest backups and restores the latest', () async {
      final target = LocalDirectoryTarget(dir);
      final stages = <BackupProgress>[];
      for (final day in [1, 2, 3]) {
        await target.upload(
          await sealAt(DateTime.utc(2026, 12, day), 'day $day'),
          onProgress: stages.add,
        );
      }

      expect(names(), [
        'airo-backup-20261202-000000.airobackup',
        'airo-backup-20261203-000000.airobackup',
      ]);
      expect(stages.last.fraction, 1);
      final manifest = await target.readLatestManifest();
      expect(manifest!.createdAt, DateTime.utc(2026, 12, 3));
      expect(await openBody((await target.downloadLatest())!), 'day 3');
    });

    test(
      'falls back to the previous backup when the newest is damaged',
      () async {
        final target = LocalDirectoryTarget(dir);
        await target.upload(await sealAt(DateTime.utc(2026, 12, 1), 'good'));
        await target.upload(await sealAt(DateTime.utc(2026, 12, 2), 'bad'));
        final newest = File(
          '${dir.path}/airo-backup-20261202-000000.airobackup',
        );
        final bytes = newest.readAsBytesSync();
        newest.writeAsBytesSync(bytes.sublist(0, bytes.length - 5));

        expect(await openBody((await target.downloadLatest())!), 'good');
      },
    );

    test(
      'a cancelled upload leaves the previous backup and no partial',
      () async {
        final target = LocalDirectoryTarget(dir);
        await target.upload(await sealAt(DateTime.utc(2026, 12, 1), 'keep'));
        File('${dir.path}/stale.airobackup.partial').writeAsStringSync('x');

        final token = BackupCancelToken();
        var calls = 0;
        await expectLater(
          target.upload(
            await sealAt(DateTime.utc(2026, 12, 2), 'new'),
            cancelToken: token,
            onProgress: (_) {
              if (++calls == 1) token.cancel();
            },
          ),
          throwsA(isA<BackupCancelledException>()),
        );

        expect(names(), ['airo-backup-20261201-000000.airobackup']);
        expect(await openBody((await target.downloadLatest())!), 'keep');
      },
    );
  });

  group('DocumentBackupTarget', () {
    test('exports one self-contained file and imports it back', () async {
      String? sentName;
      String? sentType;
      Uint8List? sentBytes;
      final target = DocumentBackupTarget(
        export: (name, type, bytes) async {
          sentName = name;
          sentType = type;
          sentBytes = bytes;
          return true;
        },
        pick: () async => sentBytes,
      );

      expect(await target.readLatestManifest(), isNull);
      await target.upload(await sealAt(DateTime.utc(2026, 12, 7), 'shared'));
      expect(sentName, 'airo-backup-20261207-000000.airobackup');
      expect(sentType, kBackupFileMediaType);
      expect(await openBody((await target.downloadLatest())!), 'shared');
    });

    test('a dismissed share sheet or picker is a cancel', () async {
      final target = DocumentBackupTarget(
        export: (_, _, _) async => false,
        pick: () async => null,
      );
      await expectLater(
        target.upload(await sealAt(DateTime.utc(2026), 'x')),
        throwsA(isA<BackupCancelledException>()),
      );
      await expectLater(
        target.downloadLatest(),
        throwsA(isA<BackupCancelledException>()),
      );
      expect(
        await DocumentBackupTarget(
          export: (_, _, _) async => true,
        ).downloadLatest(),
        isNull,
      );
    });
  });
}
