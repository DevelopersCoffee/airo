import 'package:airo_app/features/coins/presentation/widgets/coins_digest_card.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders non-happy empty state when no history exists', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CoinsDigestCard(
            subscriptions: [],
            anomalies: [],
          ),
        ),
      ),
    );

    expect(find.text('Finance digest'), findsOneWidget);
    expect(find.text('100% on-device'), findsOneWidget);
    expect(find.text('Not enough history yet'), findsOneWidget);
    expect(
      find.text(
        'Based on your on-device transaction history — not financial advice',
      ),
      findsOneWidget,
    );
  });

  testWidgets('shows Pro badge when isPro is false and invokes upgrade callback', (tester) async {
    var upgradeTapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CoinsDigestCard(
            isPro: false,
            onUpgradeTapped: () => upgradeTapped = true,
          ),
        ),
      ),
    );

    expect(find.text('PRO'), findsOneWidget);
    await tester.tap(find.text('PRO'));
    expect(upgradeTapped, isTrue);
  });

  testWidgets('renders recurring subscriptions and spending anomalies with descriptive copy', (tester) async {
    final now = DateTime(2026, 8, 15);
    final tx1 = Transaction(
      id: 'tx_netflix_1',
      description: 'Netflix',
      amountCents: 19900,
      type: TransactionType.expense,
      transactionDate: now,
      createdAt: now,
      accountId: 'acc1',
      categoryId: 'cat_sub',
    );
    final tx2 = Transaction(
      id: 'tx_netflix_2',
      description: 'Netflix',
      amountCents: 24900,
      type: TransactionType.expense,
      transactionDate: now.add(const Duration(days: 30)),
      createdAt: now.add(const Duration(days: 30)),
      accountId: 'acc1',
      categoryId: 'cat_sub',
    );

    final sub = DetectedSubscription(
      merchantKey: 'netflix',
      merchantLabel: 'Netflix',
      cycle: RecurrenceCycle.monthly,
      currentAmountCents: 24900,
      occurrences: [tx1, tx2],
      confidence: 0.95,
    );

    final anomaly = SpendingAnomaly(
      type: SpendingAnomalyType.priceIncrease,
      transaction: tx2,
      previousAmountCents: 19900,
      deltaCents: 5000,
      deltaPercent: 25.1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CoinsDigestCard(
            subscriptions: [sub],
            anomalies: [anomaly],
            formatCents: (cents) => '₹${(cents / 100).toStringAsFixed(0)}',
          ),
        ),
      ),
    );

    expect(find.text('Finance digest'), findsOneWidget);
    expect(find.text('Spending alerts'), findsOneWidget);
    expect(find.text('Netflix rose by ₹50 (+25%)'), findsOneWidget);
    expect(find.text('Recurring charges'), findsOneWidget);
    expect(find.text('Netflix (monthly)'), findsOneWidget);
    expect(find.text('₹249'), findsOneWidget);
    expect(
      find.text(
        'Based on your on-device transaction history — not financial advice',
      ),
      findsOneWidget,
    );
  });
}
