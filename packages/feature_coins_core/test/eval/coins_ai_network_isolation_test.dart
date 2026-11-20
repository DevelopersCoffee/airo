import 'dart:io';

import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

import '../support/fake_word_bag_embedder.dart';

void main() {
  group('Coins AI Network Isolation (COINS-AI-8 Invariant)', () {
    test(
      'all AI financial operations execute with zero network sockets or HTTP requests',
      () async {
        await HttpOverrides.runZoned(
          () async {
            // 1. Transaction Auto-Categorization (Embeddings + Cache + kNN)
            final categorizer = MerchantCategorizer(
              embedder: FakeWordBagEmbedder(),
            );

            categorizer.recordCorrection(
              'Swiggy',
              const MerchantCategory('food', 'Food & Dining'),
            );
            final category = categorizer.categorize('Swiggy Bangalore');
            expect(category.categoryId, 'food');

            // 2. Deterministic Recurrence & Anomaly Detection
            const detector = RecurrenceAnomalyDetector();
            final now = DateTime.now();
            final transactions = [
              Transaction(
                id: 't1',
                accountId: 'acc1',
                type: TransactionType.expense,
                categoryId: 'entertainment',
                amountCents: 1599,
                description: 'Netflix',
                transactionDate: now.subtract(const Duration(days: 62)),
                createdAt: now.subtract(const Duration(days: 62)),
              ),
              Transaction(
                id: 't2',
                accountId: 'acc1',
                type: TransactionType.expense,
                categoryId: 'entertainment',
                amountCents: 1599,
                description: 'Netflix',
                transactionDate: now.subtract(const Duration(days: 31)),
                createdAt: now.subtract(const Duration(days: 31)),
              ),
              Transaction(
                id: 't3',
                accountId: 'acc1',
                type: TransactionType.expense,
                categoryId: 'entertainment',
                amountCents: 1599,
                description: 'Netflix',
                transactionDate: now,
                createdAt: now,
              ),
            ];

            final subscriptions = detector.detectSubscriptions(transactions);
            expect(subscriptions, hasLength(1));
            expect(subscriptions.first.merchantLabel, 'Netflix');

            // 3. Bank SMS / Financial Alert Parsing
            final messageParser = FinanceMessageParser(
              now: () => DateTime(2026, 8, 15, 12, 0, 0),
            );
            const sampleSms =
                'Dear UPI user, A/C *1234 debited by Rs. 450.00 on 15-08-2026 at Starbucks UPI ref 9876543210. Bal: Rs. 15,400.00';
            final parsedTransaction = messageParser.parse(sampleSms);
            expect(parsedTransaction, isNotNull);
            expect(parsedTransaction!.amountCents, 45000);
            expect(parsedTransaction.description, contains('Starbucks'));

            // 4. Quick Add Natural Language Regex Parsing
            const quickParser = QuickAddExpenseParser();
            final quickAdd = quickParser.parse('Lunch ₹120');
            expect(quickAdd, isNotNull);
            expect(quickAdd!.amountCents, 12000);
            expect(quickAdd.description, 'Lunch');
          },
          createHttpClient: (context) => throw const SocketException(
            'NETWORK ISOLATION VIOLATION: Attempted socket connection during on-device AI inference!',
          ),
        );
      },
    );
  });
}
