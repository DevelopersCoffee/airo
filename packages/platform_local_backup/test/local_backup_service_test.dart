import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';
import 'package:platform_local_backup/sqlite_snapshot_source.dart';
import 'package:sqlite3/sqlite3.dart';

class MemoryLastSync implements LastSyncStore {
  LastSyncRecord? record;

  @override
  Future<LastSyncRecord?> read() async => record;

  @override
  Future<void> write(LastSyncRecord value) async => record = value;
}

void main() {
  const appId = 'com.developerscoffee.airo';
  const passphrase = 'correct horse battery staple';
  final cipher = BackupCipher.insecureForTesting();
  late Directory root;
  late File dbFile;
  late LocalDirectoryTarget target;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local_backup_service_');
    dbFile = File('${root.path}/app.sqlite');
    target = LocalDirectoryTarget(Directory('${root.path}/backups'));
    final db = sqlite3.open(dbFile.path)
      ..execute('PRAGMA journal_mode = WAL')
      ..execute('CREATE TABLE notes (body TEXT)')
      ..execute('PRAGMA user_version = 2')
      ..execute("INSERT INTO notes VALUES ('original')");
    db.close();
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  List<String> rows() {
    final db = sqlite3.open(dbFile.path, mode: OpenMode.readOnly);
    try {
      return [
        for (final r in db.select('SELECT body FROM notes'))
          r['body'] as String,
      ];
    } finally {
      db.close();
    }
  }

  void write(String body) {
    sqlite3.open(dbFile.path)
      ..execute('INSERT INTO notes VALUES (?)', [body])
      ..close();
  }

  LocalBackupService service({
    String id = appId,
    String device = 'install-a',
    int schema = 2,
    MemoryLastSync? sync,
    BackupSizeLimits limits = const BackupSizeLimits(),
  }) => LocalBackupService(
    appId: id,
    deviceId: device,
    source: SqliteSnapshotSource(
      databaseFile: dbFile,
      schemaVersion: schema,
      runOffMainIsolate: false,
    ),
    cipher: cipher,
    workDirectory: Directory('${root.path}/work'),
    lastSync: sync ?? MemoryLastSync(),
    limits: limits,
  );

  bool workIsEmpty() {
    final work = Directory('${root.path}/work');
    return !work.existsSync() || work.listSync().isEmpty;
  }

  test(
    'backs up and restores end to end, leaving no plaintext behind',
    () async {
      final sync = MemoryLastSync();
      final stages = <BackupStage>[];
      final outcome = await service(sync: sync).backUp(
        target: target,
        passphrase: passphrase,
        onProgress: (p) => stages.add(p.stage),
      );
      expect(outcome, isA<BackupCompleted>());
      final manifest = (outcome as BackupCompleted).manifest;
      expect(manifest.schemaVersion, 2);
      expect(outcome.overSoftLimit, isFalse);
      expect(sync.record!.sha256, manifest.sha256);
      expect(
        stages,
        containsAllInOrder([
          BackupStage.snapshot,
          BackupStage.encrypt,
          BackupStage.upload,
        ]),
      );
      expect(workIsEmpty(), isTrue);

      write('after backup');
      final restored = await service(
        sync: sync,
      ).restore(target: target, passphrase: passphrase);
      expect(restored, isA<RestoreCompleted>());
      expect((restored as RestoreCompleted).match, BackupSchemaMatch.current);
      expect(rows(), ['original']);
      expect(workIsEmpty(), isTrue);
    },
  );

  test('an older backup restores and asks for migration', () async {
    await service().backUp(target: target, passphrase: passphrase);
    final restored = await service(
      schema: 3,
    ).restore(target: target, passphrase: passphrase);
    expect(
      (restored as RestoreCompleted).match,
      BackupSchemaMatch.needsMigration,
    );
  });

  test('nothing to restore', () async {
    expect(
      await service().restore(target: target, passphrase: passphrase),
      isA<RestoreNothingFound>(),
    );
  });

  test(
    'wrong passphrase, foreign app and newer schema leave data alone',
    () async {
      await service().backUp(target: target, passphrase: passphrase);
      write('local only');

      await expectLater(
        service().restore(target: target, passphrase: 'not the passphrase!!'),
        throwsA(isA<BackupKeyRejectedException>()),
      );
      await expectLater(
        service(
          id: 'com.developerscoffee.other',
        ).restore(target: target, passphrase: passphrase),
        throwsA(isA<ForeignBackupException>()),
      );
      await expectLater(
        service(schema: 1).restore(target: target, passphrase: passphrase),
        throwsA(isA<NewerSchemaBackupException>()),
      );
      expect(rows(), ['original', 'local only']);
      expect(workIsEmpty(), isTrue);
    },
  );

  test('a newer backup from another device needs confirmation', () async {
    final phone = MemoryLastSync();
    final tablet = MemoryLastSync();
    await service(
      device: 'phone',
      sync: phone,
    ).backUp(target: target, passphrase: passphrase);
    await Future<void>.delayed(const Duration(seconds: 1));
    // A fresh install has never seen the phone's backup, so it asks too.
    expect(
      await service(
        device: 'tablet',
        sync: tablet,
      ).backUp(target: target, passphrase: passphrase),
      isA<BackupNeedsConfirmation>(),
    );
    await service(device: 'tablet', sync: tablet).backUp(
      target: target,
      passphrase: passphrase,
      overwriteNewerRemote: true,
    );

    final blocked = await service(
      device: 'phone',
      sync: phone,
    ).backUp(target: target, passphrase: passphrase);
    expect(blocked, isA<BackupNeedsConfirmation>());
    expect((blocked as BackupNeedsConfirmation).remote.deviceId, 'tablet');
    expect(workIsEmpty(), isTrue);

    final forced = await service(device: 'phone', sync: phone).backUp(
      target: target,
      passphrase: passphrase,
      overwriteNewerRemote: true,
    );
    expect(forced, isA<BackupCompleted>());
  });

  test('size limits: soft warns, hard refuses', () async {
    final size = dbFile.lengthSync();
    final soft = await service(
      limits: BackupSizeLimits(softWarningBytes: 1, hardCapBytes: size * 4),
    ).backUp(target: target, passphrase: passphrase);
    expect((soft as BackupCompleted).overSoftLimit, isTrue);

    await expectLater(
      service(
        limits: const BackupSizeLimits(softWarningBytes: 1, hardCapBytes: 10),
      ).backUp(target: target, passphrase: passphrase),
      throwsA(isA<BackupTooLargeException>()),
    );
    await expectLater(
      service(
        limits: const BackupSizeLimits(softWarningBytes: 1, hardCapBytes: 10),
      ).restore(target: target, passphrase: passphrase),
      throwsA(isA<BackupTooLargeException>()),
    );
    expect(workIsEmpty(), isTrue);
  });

  test('cancel before upload stores nothing', () async {
    final token = BackupCancelToken();
    await expectLater(
      service().backUp(
        target: target,
        passphrase: passphrase,
        cancelToken: token,
        onProgress: (p) {
          if (p.stage == BackupStage.encrypt) token.cancel();
        },
      ),
      throwsA(isA<BackupCancelledException>()),
    );
    expect(await target.readLatestManifest(), isNull);
    expect(workIsEmpty(), isTrue);
  });
}
