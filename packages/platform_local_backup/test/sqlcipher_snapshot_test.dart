import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:platform_local_backup/platform_local_backup.dart';
import 'package:platform_local_backup/sqlite_snapshot_source.dart';
import 'package:sqlite3/sqlite3.dart';

/// These tests need SQLite to be SQLCipher. CI links plain SQLite, so the
/// SQLCipher group skips there; run it locally by setting
/// `name: sqlcipher` under `hooks.user_defines.sqlite3` in pubspec.yaml with
/// libsqlcipher installed.
final bool _hasSqlCipher = () {
  final db = sqlite3.openInMemory();
  try {
    return db.select('PRAGMA cipher_version').isNotEmpty;
  } finally {
    db.close();
  }
}();

class _MemoryLastSync implements LastSyncStore {
  LastSyncRecord? record;

  @override
  Future<LastSyncRecord?> read() async => record;

  @override
  Future<void> write(LastSyncRecord value) async => record = value;
}

const _marker = 'PLAINTEXT-MARKER-sqlcipher-row-77';
final _sqliteHeader = utf8.encode('SQLite format 3');

void main() {
  group('snapshot payload framing', () {
    test('a plain snapshot passes through unchanged', () {
      final file = Uint8List.fromList([..._sqliteHeader, 0, 1, 2]);
      expect(encodeSnapshotPayload(file), same(file));
      final (bytes, key) = decodeSnapshotPayload(file);
      expect(bytes, file);
      expect(key, isNull);
    });

    test('a keyed snapshot carries its one-off key', () {
      final file = Uint8List.fromList([9, 8, 7]);
      final key = Uint8List.fromList(List.generate(32, (i) => i));
      final (bytes, decodedKey) = decodeSnapshotPayload(
        encodeSnapshotPayload(file, fileKey: key),
      );
      expect(bytes, file);
      expect(decodedKey, key);
      expect(
        () => encodeSnapshotPayload(file, fileKey: Uint8List(16)),
        throwsArgumentError,
      );
    });
  });

  late Directory root;
  late File dbFile;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('local_backup_cipher_');
    dbFile = File('${root.path}/app.sqlite');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  SqliteSnapshotSource source(String? key) => SqliteSnapshotSource(
    databaseFile: dbFile,
    schemaVersion: 5,
    runOffMainIsolate: false,
    atRestKey: key == null ? null : () async => key,
  );

  test(
    'without SQLCipher linked, a key is refused instead of writing plaintext',
    () async {
      sqlite3.open(dbFile.path)
        ..execute('CREATE TABLE t (x)')
        ..close();
      await expectLater(
        source('device-key').createSnapshot(Directory('${root.path}/work')),
        throwsStateError,
      );
      expect(Directory('${root.path}/work').listSync(), isEmpty);
    },
    skip: _hasSqlCipher ? 'SQLCipher is linked' : false,
  );

  group('SQLCipher', skip: _hasSqlCipher ? false : 'SQLCipher not linked', () {
    void seed(String key) {
      sqlite3.open(dbFile.path)
        ..execute("PRAGMA key = '$key'")
        ..execute('PRAGMA journal_mode = WAL')
        ..execute('CREATE TABLE notes (body TEXT)')
        ..execute('PRAGMA user_version = 5')
        ..execute('INSERT INTO notes VALUES (?)', [_marker])
        ..close();
    }

    List<String> rows(String key) {
      final db = sqlite3.open(dbFile.path)..execute("PRAGMA key = '$key'");
      try {
        return [
          for (final r in db.select('SELECT body FROM notes'))
            r['body'] as String,
        ];
      } finally {
        db.close();
      }
    }

    /// Every file under [root] that holds the marker or a plain SQLite
    /// header, other than the ones the test itself wrote.
    List<String> plaintextFiles() => [
      for (final entity in root.listSync(recursive: true))
        if (entity is File && _isPlain(entity.readAsBytesSync())) entity.path,
    ];

    test(
      'snapshot is encrypted under a one-off key, never plaintext',
      () async {
        seed('device-a');
        final snapshot = await source(
          'device-a',
        ).createSnapshot(Directory('${root.path}/work'));

        expect(snapshot.fileKey, hasLength(32));
        expect(snapshot.schemaVersion, 5);
        expect(plaintextFiles(), isEmpty);

        final hex = snapshot.fileKey!
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        final db = sqlite3.open(snapshot.file.path)
          ..execute("PRAGMA key = \"x'$hex'\"");
        expect(db.select('SELECT body FROM notes').single['body'], _marker);
        db.close();
        // The device key does not open it.
        expect(
          () => sqlite3.open(snapshot.file.path)
            ..execute("PRAGMA key = 'device-a'")
            ..select('SELECT * FROM notes'),
          throwsA(isA<SqliteException>()),
        );
      },
    );

    test('round trip through the service writes no plaintext file, and '
        'restores onto a device with a different at-rest key', () async {
      seed('device-a');
      final cipher = BackupCipher.insecureForTesting();
      final target = LocalDirectoryTarget(Directory('${root.path}/backups'));
      LocalBackupService service(String key) => LocalBackupService(
        appId: 'com.developerscoffee.airo',
        deviceId: 'install',
        source: source(key),
        cipher: cipher,
        workDirectory: Directory('${root.path}/work'),
        lastSync: _MemoryLastSync(),
      );

      await service(
        'device-a',
      ).backUp(target: target, passphrase: 'pass phrase 1');
      expect(plaintextFiles(), isEmpty);

      // A new device: same file path, different at-rest key, no data yet.
      dbFile.deleteSync();
      for (final s in ['-wal', '-shm']) {
        final f = File('${dbFile.path}$s');
        if (f.existsSync()) f.deleteSync();
      }
      sqlite3.open(dbFile.path)
        ..execute("PRAGMA key = 'device-b'")
        ..execute('CREATE TABLE notes (body TEXT)')
        ..close();

      final outcome = await service(
        'device-b',
      ).restore(target: target, passphrase: 'pass phrase 1');
      expect(outcome, isA<RestoreCompleted>());
      expect(rows('device-b'), [_marker]);
      expect(plaintextFiles(), isEmpty);
      expect(Directory('${root.path}/work').listSync(), isEmpty);
    });
  });
}

bool _isPlain(List<int> bytes) {
  if (bytes.length >= _sqliteHeader.length) {
    var header = true;
    for (var i = 0; i < _sqliteHeader.length; i++) {
      if (bytes[i] != _sqliteHeader[i]) {
        header = false;
        break;
      }
    }
    if (header) return true;
  }
  return latin1.decode(bytes, allowInvalid: true).contains(_marker);
}
