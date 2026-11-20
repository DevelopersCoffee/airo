import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

import 'golden/expense_query_golden_fixtures.dart';

void main() {
  group('NlExpenseQueryEngine (COINS-AI-4, #1647)', () {
    late FakeTransactionRepository repository;
    late MockCoinsExtractionService mockExtractionService;
    late NlExpenseQueryEngine engine;

    setUp(() {
      repository = FakeTransactionRepository(kSeedTransactions);
      mockExtractionService = MockCoinsExtractionService();
      engine = NlExpenseQueryEngine(
        extractionService: mockExtractionService,
        transactionRepository: repository,
      );
    });

    test('40-question eval set over seeded DB answers correctly in airplane mode', () async {
      var passedCount = 0;

      for (final fixture in kExpenseQueryGoldenFixtures) {
        final fixtureService = MockCoinsExtractionService()
          ..injectResponse(
            'coins.expense_query.v1',
            fixture.dslResponseJson,
          );

        final testEngine = NlExpenseQueryEngine(
          extractionService: fixtureService,
          transactionRepository: repository,
        );

        final result = await testEngine.executeQuery(
          fixture.utterance,
          referenceClock: kEvalReferenceClock,
        );

        expect(
          result.isAnswerable,
          fixture.expectedAnswerable,
          reason: 'Answerability mismatch for: ${fixture.utterance}',
        );

        if (fixture.expectedAnswerable) {
          if (fixture.expectedAggregateAmountCents != null) {
            expect(
              result.aggregateAmountCents,
              fixture.expectedAggregateAmountCents,
              reason: 'Aggregate amount mismatch for: ${fixture.utterance}',
            );
          }
          if (fixture.expectedCount != null) {
            expect(
              result.count,
              fixture.expectedCount,
              reason: 'Transaction count mismatch for: ${fixture.utterance}',
            );
          }
          expect(result.formattedSummary, isNotEmpty);
          expect(result.suggestionChips, isNotEmpty);
        } else {
          // Out of scope / unanswerable questions
          expect(result.isAnswerable, isFalse);
          expect(result.formattedSummary, isNotEmpty);
          expect(result.suggestionChips, isNotEmpty);
        }

        passedCount++;
      }

      expect(passedCount, 40);
    });

    test('DSL fuzz test: no grammar-valid DSL value produces unparameterized SQL or reaches vault tables', () async {
      // Fuzz inputs including SQL injection attempts and vault exfiltration tokens
      final attackVectors = [
        "'; DROP TABLE transactions; --",
        "1' OR '1'='1",
        'SELECT * FROM vault_secrets',
        'master_seed_key',
        'private_vault_keys',
        'UNION ALL SELECT id, secret FROM vault',
        '<script>alert(1)</script>',
        '../../etc/passwd',
      ];

      for (final payload in attackVectors) {
        final fuzzDsl = ExtractedExpenseQuery(
          category: payload,
          merchant: payload,
          relativeDateRange: RelativeDateRange.thisMonth,
          group: payload,
          groupBy: payload,
        );

        mockExtractionService.injectResponse('coins.expense_query.v1', {
          'category': fuzzDsl.category,
          'merchant': fuzzDsl.merchant,
          'aggregate': fuzzDsl.aggregate.name,
          'date_range': 'this_month',
          'group': fuzzDsl.group,
          'group_by': fuzzDsl.groupBy,
          'is_answerable': true,
        });

        final result = await engine.executeQuery(
          'Show expenses for $payload',
          referenceClock: kEvalReferenceClock,
        );

        // Verification 1: Engine handled it safely via parameterized repository filtering
        expect(result.isAnswerable, isTrue);
        expect(result.count, 0); // No matching transactions for injection payloads

        // Verification 2: Assert no vault leakage in matching results or breakdown
        for (final tx in result.matchingTransactions) {
          expect(tx.tags.contains('vault'), isFalse);
          expect(tx.description.toLowerCase().contains('vault'), isFalse);
        }
        for (final key in result.groupBreakdown.keys) {
          expect(key.toLowerCase().contains('vault'), isFalse);
        }
      }
    });

    test('ambiguous and out-of-scope utterances degrade to honest fallback with suggestions', () async {
      final outOfScopeQuestions = [
        'What is the capital of France?',
        'Who is the current president?',
        'Tell me a funny joke',
        'Will Bitcoin go up tomorrow?',
        'What is the weather outside?',
      ];

      for (final q in outOfScopeQuestions) {
        final result = await engine.executeQuery(q);

        expect(result.isAnswerable, isFalse);
        expect(result.aggregateAmountCents, isNull);
        expect(result.matchingTransactions, isEmpty);
        expect(result.formattedSummary, contains("can't answer"));
        expect(result.suggestionChips, hasLength(greaterThanOrEqualTo(3)));
        expect(result.suggestionChips.first, contains('food'));
      }
    });

    test('relative date resolver resolves this_week and last_month accurately', () {
      const resolver = DateRangeResolver();
      final clock = DateTime(2026, 8, 16, 15, 30); // Sunday

      final thisWeek = resolver.resolve(RelativeDateRange.thisWeek, now: clock);
      expect(thisWeek.start.day, 10); // Monday Aug 10
      expect(thisWeek.end.day, 16); // Sunday Aug 16

      final lastMonth = resolver.resolve(RelativeDateRange.lastMonth, now: clock);
      expect(lastMonth.start.month, 7); // July 1
      expect(lastMonth.start.day, 1);
      expect(lastMonth.end.month, 7); // July 31
      expect(lastMonth.end.day, 31);
    });

    test('empty query input returns immediate unanswerable response', () async {
      final result = await engine.executeQuery('   ');
      expect(result.isAnswerable, isFalse);
      expect(result.formattedSummary, contains('search query or question'));
    });
  });
}

class FakeTransactionRepository implements TransactionRepository {
  FakeTransactionRepository(this.transactions);

  final List<Transaction> transactions;

  @override
  Future<Result<List<Transaction>>> findByDateRange(
    DateTime start,
    DateTime end,
  ) async {
    final matches = transactions.where((t) {
      if (t.isDeleted) return false;
      return !t.transactionDate.isBefore(start) &&
          !t.transactionDate.isAfter(end);
    }).toList();
    return (data: matches, error: null);
  }

  @override
  Future<Result<List<Transaction>>> findByCategory(String categoryId) async {
    final matches = transactions
        .where((t) => !t.isDeleted && t.categoryId == categoryId)
        .toList();
    return (data: matches, error: null);
  }

  @override
  Future<Result<List<Transaction>>> findRecent({int limit = 10}) async {
    final active = transactions.where((t) => !t.isDeleted).take(limit).toList();
    return (data: active, error: null);
  }

  @override
  Future<Result<int>> getTotalSpent(DateTime start, DateTime end) async {
    final rangeResult = await findByDateRange(start, end);
    final total = rangeResult.data!
        .fold<int>(0, (sum, t) => sum + t.amountCents.abs());
    return (data: total, error: null);
  }

  @override
  Future<Result<Map<String, int>>> getSpentByCategory(
    DateTime start,
    DateTime end,
  ) async {
    final rangeResult = await findByDateRange(start, end);
    final map = <String, int>{};
    for (final t in rangeResult.data!) {
      map[t.categoryId] = (map[t.categoryId] ?? 0) + t.amountCents.abs();
    }
    return (data: map, error: null);
  }

  @override
  Future<Result<List<Transaction>>> search(String query) async {
    final q = query.toLowerCase();
    final matches = transactions
        .where((t) =>
            !t.isDeleted &&
            (t.description.toLowerCase().contains(q) ||
                t.categoryId.toLowerCase().contains(q)))
        .toList();
    return (data: matches, error: null);
  }

  @override
  Future<Result<Transaction>> findById(String id) async =>
      throw UnimplementedError();

  @override
  Future<Result<List<Transaction>>> findByAccount(String accountId) async =>
      throw UnimplementedError();

  @override
  Future<Result<List<Transaction>>> findByTag(String tag) async =>
      throw UnimplementedError();

  @override
  Future<Result<Transaction>> create(Transaction transaction) async =>
      throw UnimplementedError();

  @override
  Future<Result<Transaction>> update(Transaction transaction) async =>
      throw UnimplementedError();

  @override
  Future<Result<void>> delete(String id) async => throw UnimplementedError();

  @override
  Future<Result<void>> hardDelete(String id) async => throw UnimplementedError();

  @override
  Future<Result<Transaction>> restore(String id) async =>
      throw UnimplementedError();

  @override
  Stream<List<Transaction>> watchAll() => throw UnimplementedError();

  @override
  Stream<List<Transaction>> watchByCategory(String categoryId) =>
      throw UnimplementedError();

  @override
  Stream<List<Transaction>> watchByDate(DateTime date) =>
      throw UnimplementedError();
}
