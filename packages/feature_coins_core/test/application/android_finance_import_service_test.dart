import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:feature_coins_core/src/application/services/android_finance_import_service.dart';
import 'package:feature_coins_core/src/application/services/finance_chat_ingestion_service.dart';
import 'package:feature_coins_core/src/repositories/transaction_repository.dart';
import 'package:feature_coins_core/src/services/finance_message_parser.dart';
import 'package:test/test.dart';

class _FakeTransactionRepository implements TransactionRepository {
  final Map<String, Transaction> items = {};

  @override
  Future<Result<Transaction>> create(Transaction transaction) async {
    items[transaction.id] = transaction;
    return (data: transaction, error: null);
  }

  @override
  Future<Result<Transaction>> update(Transaction transaction) async {
    items[transaction.id] = transaction;
    return (data: transaction, error: null);
  }

  @override
  Future<Result<List<Transaction>>> findByTag(String tag) async {
    final matches = items.values.where((t) => t.tags.contains(tag)).toList();
    return (data: matches, error: null);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('AndroidFinanceImportService', () {
    late _FakeTransactionRepository repository;
    late FinanceChatIngestionService ingestionService;

    setUp(() {
      repository = _FakeTransactionRepository();
      ingestionService = FinanceChatIngestionService(
        parser: const FinanceMessageParser(),
        repository: repository,
      );
    });

    test('refuses to import when permission is disabled', () async {
      final service = AndroidFinanceImportService(
        ingestionService: ingestionService,
        permissionReader: () async => AndroidFinanceImportPermission.disabled,
      );

      final result = await service.importText(
        'Debited Rs 450 at Swiggy on 10-08-2026',
        accountId: 'acc_1',
      );

      expect(result.status, AndroidFinanceImportStatus.permissionDisabled);
      expect(repository.items, isEmpty);
    });

    test(
      'imports bank SMS and queues for review when permission is enabled',
      () async {
        final service = AndroidFinanceImportService(
          ingestionService: ingestionService,
          permissionReader: () async => AndroidFinanceImportPermission.enabled,
        );

        final result = await service.importText(
          'Debited Rs. 450.00 at Swiggy UPI on 10-08-2026',
          accountId: 'acc_1',
        );

        expect(result.status, AndroidFinanceImportStatus.queuedForReview);
        expect(repository.items.length, 1);
        final created = repository.items.values.first;
        expect(created.amountCents, -45000); // Expense is negative
        expect(created.tags, contains('source:android_import'));
        expect(created.tags, contains('review:pending'));
      },
    );

    test(
      'ignores sensitive OTP messages without creating transactions',
      () async {
        final service = AndroidFinanceImportService(
          ingestionService: ingestionService,
          permissionReader: () async => AndroidFinanceImportPermission.enabled,
        );

        final result = await service.importText(
          'Your OTP for transaction of Rs 450 is 123456. Do not share.',
          accountId: 'acc_1',
        );

        expect(result.status, AndroidFinanceImportStatus.ignored);
        expect(repository.items, isEmpty);
      },
    );
  });
}
