import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';
import 'package:platform_local_backup/sqlite_snapshot_source.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory root;
  late File dbFile;
  late Directory work;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local_backup_sqlite_');
    dbFile = File('${root.path}/app.sqlite');
    work = Directory('${root.path}/work');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  Database openLive() => sqlite3.open(dbFile.path);

  void seed(Database db, {int userVersion = 3}) {
    db.execute('PRAGMA journal_mode = WAL');
    db.execute('PRAGMA wal_autocheckpoint = 0');
    db.execute('CREATE TABLE notes (id INTEGER PRIMARY KEY, body TEXT)');
    db.execute('PRAGMA user_version = $userVersion');
  }

  List<String> bodies(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      return [
        for (final row in db.select('SELECT body FROM notes ORDER BY id'))
          row['body'] as String,
      ];
    } finally {
      db.close();
    }
  }

  SqliteSnapshotSource source({
    int schemaVersion = 3,
    Future<void> Function()? close,
    Future<void> Function()? reopen,
  }) => SqliteSnapshotSource(
    databaseFile: dbFile,
    schemaVersion: schemaVersion,
    closeDatabase: close,
    reopenDatabase: reopen,
    runOffMainIsolate: false,
  );

  test('snapshot includes rows that are still only in the WAL', () async {
    final live = openLive();
    seed(live);
    live.execute("INSERT INTO notes (body) VALUES ('first'), ('second')");
    expect(File('${dbFile.path}-wal').lengthSync(), greaterThan(0));

    final snapshot = await source().createSnapshot(work);
    live.close();

    expect(snapshot.schemaVersion, 3);
    expect(bodies(snapshot.file.path), ['first', 'second']);
    expect(File('${snapshot.file.path}-wal').existsSync(), isFalse);
  });

  test('snapshot runs through runOffMain by default', () async {
    final live = openLive();
    seed(live);
    live.execute("INSERT INTO notes (body) VALUES ('isolate')");
    live.close();

    final snapshot = await SqliteSnapshotSource(
      databaseFile: dbFile,
      schemaVersion: 3,
    ).createSnapshot(work);

    expect(bodies(snapshot.file.path), ['isolate']);
  });

  test('restore swaps the snapshot in and removes pre-restore files', () async {
    final live = openLive();
    seed(live);
    live.execute("INSERT INTO notes (body) VALUES ('kept')");
    final snapshot = await source().createSnapshot(work);
    live.execute("INSERT INTO notes (body) VALUES ('after backup')");

    final calls = <String>[];
    await source(
      close: () async {
        live.close();
        calls.add('close');
      },
      reopen: () async => calls.add('reopen'),
    ).restore(snapshot);

    expect(calls, ['close', 'reopen']);
    expect(bodies(dbFile.path), ['kept']);
    expect(snapshot.file.existsSync(), isFalse);
    final leftovers = root
        .listSync()
        .where((e) => e.path.endsWith(kPreRestoreSuffix))
        .toList();
    expect(leftovers, isEmpty);
  });

  test(
    'corrupt snapshot is rejected before the live database is touched',
    () async {
      final live = openLive();
      seed(live);
      live.execute("INSERT INTO notes (body) VALUES ('live')");
      live.close();
      final bad = File('${root.path}/bad.sqlite')
        ..writeAsBytesSync(List<int>.filled(4096, 7));

      var closed = false;
      await expectLater(
        source(
          close: () async => closed = true,
        ).restore(BackupSnapshot(file: bad, schemaVersion: 3)),
        throwsA(isA<SnapshotCorruptException>()),
      );
      expect(closed, isFalse);
      expect(bodies(dbFile.path), ['live']);
    },
  );

  test('snapshot from a newer schema is refused', () async {
    final live = openLive();
    seed(live, userVersion: 9);
    live.close();
    final snapshot = await source(schemaVersion: 9).createSnapshot(work);

    await expectLater(
      source(schemaVersion: 3).restore(snapshot),
      throwsA(
        isA<NewerSchemaBackupException>()
            .having((e) => e.backupSchema, 'backupSchema', 9)
            .having((e) => e.supportedSchema, 'supportedSchema', 3),
      ),
    );
  });

  test('a failed swap rolls back to the previous data', () async {
    final live = openLive();
    seed(live);
    live.execute("INSERT INTO notes (body) VALUES ('original')");
    final snapshot = await source().createSnapshot(work);
    live.execute("INSERT INTO notes (body) VALUES ('newer')");

    var reopened = false;
    await expectLater(
      source(
        close: () async {
          live.close();
          // Simulate the snapshot vanishing mid-restore.
          await snapshot.file.delete();
        },
        reopen: () async => reopened = true,
      ).restore(snapshot),
      throwsA(isA<RestoreRolledBackException>()),
    );

    expect(reopened, isTrue);
    expect(bodies(dbFile.path), ['original', 'newer']);
    expect(File('${dbFile.path}$kPreRestoreSuffix').existsSync(), isFalse);
  });

  test('recoverInterruptedRestore puts pre-restore files back', () async {
    final live = openLive();
    seed(live);
    live.execute("INSERT INTO notes (body) VALUES ('before crash')");
    live.close();
    dbFile.renameSync('${dbFile.path}$kPreRestoreSuffix');
    dbFile.writeAsBytesSync([1, 2, 3]);

    expect(await source().recoverInterruptedRestore(), isTrue);
    expect(bodies(dbFile.path), ['before crash']);
    expect(await source().recoverInterruptedRestore(), isFalse);
  });
}
