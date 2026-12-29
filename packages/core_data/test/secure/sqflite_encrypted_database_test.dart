import 'package:core_data/core_data.dart';
import 'package:core_domain/core_domain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

/// Android's `execSQL` refuses statements that answer with rows. The FFI
/// database used by the other tests accepts them, so it cannot show this.
class _AndroidLikeDatabase implements Database {
  final statements = <String>[];

  @override
  bool get isOpen => true;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    if (sql.contains('journal_mode')) {
      throw StateError('Queries can be performed using rawQuery methods only.');
    }
    statements.add(sql);
  }

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    statements.add(sql);
    return [
      {'journal_mode': 'wal'},
    ];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AndroidLikeFactory implements DatabaseFactory {
  final database = _AndroidLikeDatabase();

  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    await options?.onConfigure?.call(database);
    return database;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('opens in WAL mode on Android', () async {
    final factory = _AndroidLikeFactory();
    final database = SqfliteEncryptedDatabase(
      keyManager: InMemoryEncryptionKeyManager(),
      databaseFactory: factory,
      databasePath: 'secure.db',
    );

    final result = await database.initialize(
      const EncryptedDatabaseConfig(databaseName: 'secure.db'),
    );

    expect(result, isA<Ok<void>>());
    expect(database.isOpen, isTrue);
    expect(factory.database.statements, contains('PRAGMA journal_mode = WAL'));
  });
}
