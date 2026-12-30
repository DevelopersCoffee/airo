// ignore_for_file: depend_on_referenced_packages, prefer_initializing_formals

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
// ignore: unused_import
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';

part 'app_database_native.g.dart';

/// Sync status for offline-first support
enum SyncStatus { pending, synced, failed }

/// Database configuration
class DatabaseConfig {
  /// Whether to use encrypted database (SQLCipher)
  static bool useEncryption = !kDebugMode;

  /// Encryption key (in production, fetch from secure storage)
  static String? _encryptionKey;

  /// Set the encryption key (call before database initialization)
  static void setEncryptionKey(String key) {
    _encryptionKey = key;
  }

  /// Get the encryption key
  static String? get encryptionKey => _encryptionKey;
}

/// Transactions table for storing expense/income records
class TransactionEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get accountId => text()();
  DateTimeColumn get timestamp => dateTime()();
  IntColumn get amountCents => integer()(); // Negative for expenses
  TextColumn get description => text()();
  TextColumn get category => text()();
  TextColumn get tags =>
      text().withDefault(const Constant('[]'))(); // JSON array
  TextColumn get receiptUrl => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  TextColumn get notes => text().nullable()();
}

/// Budgets table for storing budget limits per category/tag
class BudgetEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get tag => text()(); // Category or tag name
  IntColumn get limitCents => integer()();
  IntColumn get usedCents => integer().withDefault(const Constant(0))();
  IntColumn get carryoverCents => integer().withDefault(const Constant(0))();
  IntColumn get periodMonth => integer()(); // YYYYMM format, e.g., 202411
  TextColumn get recurrence => text().withDefault(const Constant('monthly'))();
  TextColumn get carryoverBehavior =>
      text().withDefault(const Constant('none'))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  /// Name the user gave the budget; null shows the category instead.
  TextColumn get name => text().nullable()();
}

/// Accounts table for storing money accounts (checking, savings, etc.)
class AccountEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get name => text()();
  TextColumn get accountType => text()(); // checking, savings, credit_card
  TextColumn get currency => text().withDefault(const Constant('INR'))();
  IntColumn get balanceCents => integer().withDefault(const Constant(0))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Outbox table for offline-first sync operations
class OutboxEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get operationId => text().unique()();
  TextColumn get entityType => text()(); // transaction, budget, account
  TextColumn get entityId => text()();
  TextColumn get operationType => text()(); // create, update, delete
  TextColumn get payload => text()(); // JSON payload
  IntColumn get priority => integer().withDefault(
    const Constant(1),
  )(); // 0=low, 1=normal, 2=high, 3=critical
  TextColumn get status => text().withDefault(
    const Constant('pending'),
  )(); // pending, inProgress, completed, failed
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastAttemptAt => dateTime().nullable()();
}

/// Categories table for expense categorization
class CategoryEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get name => text()();
  TextColumn get iconName => text().withDefault(const Constant('category'))();
  TextColumn get colorHex => text().withDefault(const Constant('#808080'))();
  TextColumn get categoryType =>
      text().withDefault(const Constant('expense'))(); // expense, income, both
  TextColumn get parentId => text().nullable()(); // For subcategories
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Groups table for expense sharing groups
class GroupEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get name => text()();
  TextColumn get description => text().nullable()();
  TextColumn get iconUrl => text().nullable()();
  TextColumn get createdByUserId => text()();

  /// Default currency for the group.
  TextColumn get defaultCurrency => text().withDefault(const Constant('INR'))();
  BoolColumn get simplifyDebts => boolean().withDefault(const Constant(true))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get inviteCode => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Group members table
class GroupMemberEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get groupId => text()();
  TextColumn get userId => text()();
  TextColumn get displayName => text()();
  TextColumn get email => text().nullable()();
  TextColumn get avatarUrl => text().nullable()();
  TextColumn get role =>
      text().withDefault(const Constant('member'))(); // admin, member
  IntColumn get defaultSharePercent =>
      integer().withDefault(const Constant(100))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get joinedAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Shared expenses table (group expenses)
class SharedExpenseEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get groupId => text()();
  TextColumn get description => text()();
  IntColumn get totalAmountCents => integer()();

  /// Currency code for the expense.
  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();
  TextColumn get paidByUserId => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get splitType => text().withDefault(
    const Constant('equal'),
  )(); // equal, percentage, exact, shares
  TextColumn get notes => text().nullable()();
  TextColumn get receiptUrl => text().nullable()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get expenseDate => dateTime()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Split entries table (individual shares of shared expenses)
class SplitEntryRecords extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get sharedExpenseId => text()();
  TextColumn get userId => text()();
  IntColumn get amountCents => integer()();
  IntColumn get shareValue =>
      integer().withDefault(const Constant(100))(); // percentage or shares
  BoolColumn get isSettled => boolean().withDefault(const Constant(false))();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Settlements table for debt payments
class SettlementEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uuid => text().unique()();
  TextColumn get groupId => text()();
  TextColumn get fromUserId => text()();
  TextColumn get toUserId => text()();
  IntColumn get amountCents => integer()();

  /// Currency code for the settlement.
  TextColumn get currencyCode => text().withDefault(const Constant('INR'))();
  TextColumn get paymentMethod =>
      text().nullable()(); // cash, upi, bank_transfer
  TextColumn get paymentReference => text().nullable()();
  TextColumn get notes => text().nullable()();
  TextColumn get status => text().withDefault(
    const Constant('pending'),
  )(); // pending, completed, rejected
  DateTimeColumn get settledAt => dateTime().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().nullable()();
}

/// Sync metadata table for tracking sync state
class SyncMetadata extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {key};
}

/// Persisted meeting sessions for local-first Meeting Intelligence.
class MeetingRecords extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get endedAt => dateTime().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get state => text()();
  TextColumn get languageCode => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Speaker/time segments derived from final meeting transcript chunks.
class MeetingSegments extends Table {
  TextColumn get id => text()();
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get speakerLabel => text().nullable()();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Final persisted transcript chunks. Partial/live chunks stay in memory only.
class TranscriptChunks extends Table {
  TextColumn get id => text()();
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get segmentId => text().nullable().references(
    MeetingSegments,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get transcriptText => text().named('text')();
  IntColumn get startMs => integer()();
  IntColumn get endMs => integer()();
  BoolColumn get isFinal => boolean()();
  TextColumn get speakerLabel => text().nullable()();
  RealColumn get confidence => real().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class MeetingActionItems extends Table {
  TextColumn get id => text()();
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get owner => text().nullable()();
  TextColumn get description => text()();
  TextColumn get dueDateText => text().nullable()();
  BoolColumn get isCompleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class MeetingSummaries extends Table {
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get executiveSummary => text()();
  TextColumn get detailedSummary => text()();
  TextColumn get keyDecisionsJson => text()();
  TextColumn get risksJson => text()();
  TextColumn get openQuestionsJson => text()();
  TextColumn get followUpsJson => text()();
  TextColumn get blockersJson => text()();
  TextColumn get dependenciesJson => text()();
  TextColumn get nextStepsJson => text()();
  BoolColumn get isCloudSyncEligible =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {meetingId};
}

class MeetingAudioMetadata extends Table {
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get filePath => text()();
  TextColumn get codec => text()();
  IntColumn get sampleRateHz => integer()();
  IntColumn get channelCount => integer()();
  IntColumn get sizeBytes => integer()();
  TextColumn get sha256 => text().nullable()();

  @override
  Set<Column> get primaryKey => {meetingId};
}

class MeetingEmbeddings extends Table {
  TextColumn get id => text()();
  TextColumn get meetingId =>
      text().references(MeetingRecords, #id, onDelete: KeyAction.cascade)();
  TextColumn get chunkId => text().nullable().references(
    TranscriptChunks,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get dimensions => integer()();
  TextColumn get vectorJson => text()();
  TextColumn get searchableText => text()();

  @override
  Set<Column> get primaryKey => {id};
}

@DriftDatabase(
  tables: [
    TransactionEntries,
    BudgetEntries,
    AccountEntries,
    CategoryEntries,
    GroupEntries,
    GroupMemberEntries,
    SharedExpenseEntries,
    SplitEntryRecords,
    SettlementEntries,
    OutboxEntries,
    SyncMetadata,
    MeetingRecords,
    MeetingSegments,
    TranscriptChunks,
    MeetingActionItems,
    MeetingSummaries,
    MeetingAudioMetadata,
    MeetingEmbeddings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase({String? databasePath})
    : _databasePath = databasePath,
      super(_openConnection(databasePath: databasePath));

  /// For testing - allows injecting a custom executor
  AppDatabase.forTesting(super.e, {String? databasePath})
    : _databasePath = databasePath;

  final String? _databasePath;

  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await m.createTable(meetingRecords);
        await m.createTable(meetingSegments);
        await m.createTable(transcriptChunks);
        await m.createTable(meetingActionItems);
        await m.createTable(meetingSummaries);
        await m.createTable(meetingAudioMetadata);
        await m.createTable(meetingEmbeddings);
      }
      if (from < 3) {
        await _addColumnIfMissing(
          m,
          transactionEntries,
          transactionEntries.notes,
        );
        await _addColumnIfMissing(m, budgetEntries, budgetEntries.name);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = NORMAL');
      await customStatement('PRAGMA cache_size = 10000');
    },
  );

  /// Installing an older build over a newer one lowers the stored version but
  /// keeps the columns, so the next upgrade must not add them twice.
  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo<Table, Object?> table,
    GeneratedColumn<Object> column,
  ) async {
    final existing = await customSelect(
      "SELECT 1 FROM pragma_table_info('${table.actualTableName}') "
      'WHERE name = ?',
      variables: [Variable.withString(column.name)],
    ).get();
    if (existing.isEmpty) await m.addColumn(table, column);
  }

  /// Export database for backup
  Future<List<int>> exportDatabase() async {
    await customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    final file = File(await resolvedDatabasePath());
    return file.readAsBytes();
  }

  /// Restore database bytes to disk without opening the restored database.
  static Future<String> restoreBackup(
    List<int> bytes, {
    String? databasePath,
  }) async {
    final targetPath = await resolveDatabasePath(databasePath: databasePath);
    final file = File(targetPath);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return targetPath;
  }

  /// Restore database bytes for this database path.
  Future<void> restoreDatabase(List<int> bytes) async {
    await close();
    await restoreBackup(bytes, databasePath: _databasePath);
  }

  /// Get database file path
  static Future<String> getDatabasePath() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    return p.join(dbFolder.path, 'airo_money.db');
  }

  /// Resolve the active database path.
  Future<String> resolvedDatabasePath() {
    return resolveDatabasePath(databasePath: _databasePath);
  }

  static Future<String> resolveDatabasePath({String? databasePath}) async {
    if (databasePath != null) return databasePath;
    return getDatabasePath();
  }

  /// Delete all data (for account deletion/reset)
  Future<void> deleteAllData() async {
    await transaction(() async {
      await delete(meetingEmbeddings).go();
      await delete(meetingAudioMetadata).go();
      await delete(meetingSummaries).go();
      await delete(meetingActionItems).go();
      await delete(transcriptChunks).go();
      await delete(meetingSegments).go();
      await delete(meetingRecords).go();
      await delete(splitEntryRecords).go();
      await delete(settlementEntries).go();
      await delete(sharedExpenseEntries).go();
      await delete(groupMemberEntries).go();
      await delete(groupEntries).go();
      await delete(categoryEntries).go();
      await delete(transactionEntries).go();
      await delete(budgetEntries).go();
      await delete(accountEntries).go();
      await delete(outboxEntries).go();
      await delete(syncMetadata).go();
    });
  }
}

LazyDatabase _openConnection({String? databasePath}) {
  return LazyDatabase(() async {
    final file = File(
      await AppDatabase.resolveDatabasePath(databasePath: databasePath),
    );
    await _repairMalformedDatabaseFile(file);

    if (DatabaseConfig.useEncryption && DatabaseConfig.encryptionKey != null) {
      return NativeDatabase.createInBackground(
        file,
        setup: (db) {
          db.execute("PRAGMA key = '${DatabaseConfig.encryptionKey}'");
        },
      );
    }

    return NativeDatabase.createInBackground(file);
  });
}

const _sqliteHeader = 'SQLite format 3';

Future<void> _repairMalformedDatabaseFile(File file) async {
  if (!await file.exists()) return;

  final bytes = await file.readAsBytes();
  if (bytes.isEmpty) return;

  final headerLength = _sqliteHeader.length;
  if (bytes.length < headerLength) {
    await file.delete();
    return;
  }

  final header = String.fromCharCodes(bytes.take(headerLength));
  if (header != _sqliteHeader) {
    await file.delete();
  }
}
