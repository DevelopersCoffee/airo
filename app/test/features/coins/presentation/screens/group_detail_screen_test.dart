import 'package:core_app_shell/core_app_shell.dart';
import 'package:airo_app/features/coins/application/providers/group_providers.dart';
import 'package:airo_app/features/coins/application/providers/settlement_providers.dart';
import 'package:feature_coins_core/src/entities/group.dart';
import 'package:feature_coins_core/src/entities/group_member.dart';
import 'package:feature_coins_core/src/entities/settlement.dart';
import 'package:feature_coins_core/src/entities/shared_expense.dart';
import 'package:feature_coins_core/src/entities/split_entry.dart';
import 'package:feature_coins_core/src/models/balance_summary.dart';
import 'package:feature_coins_core/src/models/debt_entry.dart';
import 'package:airo_app/features/coins/presentation/screens/group_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows real simplified debts with member names and currency', (
    tester,
  ) async {
    const groupId = 'group_1';
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: DateTime(2026, 5, 13),
    );
    final members = [
      GroupMember(
        id: 'member_1',
        groupId: groupId,
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: DateTime(2026, 5, 13),
      ),
      GroupMember(
        id: 'member_2',
        groupId: groupId,
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: DateTime(2026, 5, 13),
      ),
    ];
    final summary = BalanceSummary(
      groupId: groupId,
      netBalances: const {'uday': 1250, 'rahul': -1250},
      debts: const [
        DebtEntry(
          fromUserId: 'rahul',
          toUserId: 'uday',
          amountCents: 1250,
          currencyCode: 'USD',
        ),
      ],
      simplifiedDebts: const [
        DebtEntry(
          fromUserId: 'rahul',
          toUserId: 'uday',
          amountCents: 1250,
          currencyCode: 'USD',
        ),
      ],
      totalExpensesCents: 2500,
      totalSettlementsCents: 0,
      calculatedAt: DateTime(2026, 5, 13),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(members)),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => summary),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    expect(find.text('Rahul owes Uday'), findsOneWidget);
    expect(find.textContaining(r'$12.50'), findsOneWidget);
    expect(find.text('All debts settled!'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Settle'), findsOneWidget);
  });

  testWidgets('shows expense payer names instead of raw user ids', (
    tester,
  ) async {
    const groupId = 'group_1';
    final now = DateTime(2026, 5, 13);
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );
    final members = [
      GroupMember(
        id: 'member_1',
        groupId: groupId,
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: now,
      ),
      GroupMember(
        id: 'member_2',
        groupId: groupId,
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: now,
      ),
    ];
    final expense = SharedExpense(
      id: 'expense_1',
      groupId: groupId,
      description: 'Dinner',
      totalAmountCents: 2400,
      currencyCode: 'USD',
      categoryId: 'food',
      paidByUserId: 'uday',
      splits: [
        SplitEntry(
          id: 'split_1',
          sharedExpenseId: 'expense_1',
          userId: 'uday',
          amountCents: 1200,
          createdAt: now,
        ),
        SplitEntry(
          id: 'split_2',
          sharedExpenseId: 'expense_1',
          userId: 'rahul',
          amountCents: 1200,
          createdAt: now,
        ),
      ],
      expenseDate: now,
      createdAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(members)),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value([expense])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => _settledSummary(groupId, now)),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Dinner'), findsOneWidget);
    expect(find.text('Paid by Uday'), findsOneWidget);
    expect(find.text('Paid by uday'), findsNothing);
  });

  testWidgets('shows completed settlement history with member names', (
    tester,
  ) async {
    const groupId = 'group_1';
    final now = DateTime(2026, 5, 13);
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );
    final members = [
      GroupMember(
        id: 'member_1',
        groupId: groupId,
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: now,
      ),
      GroupMember(
        id: 'member_2',
        groupId: groupId,
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: now,
      ),
    ];
    final settlement = Settlement(
      id: 'settlement_1',
      groupId: groupId,
      fromUserId: 'rahul',
      toUserId: 'uday',
      amountCents: 1250,
      currencyCode: 'USD',
      status: SettlementStatus.completed,
      settlementDate: now,
      createdAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(members)),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => _settledSummary(groupId, now)),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value([settlement])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    expect(find.text('Settlement History'), findsOneWidget);
    expect(find.text('Rahul paid Uday'), findsOneWidget);
    expect(find.textContaining(r'$12.50'), findsWidgets);
  });

  testWidgets('tapping breakdown icon on debt opens explanation sheet with preserved totals', (
    tester,
  ) async {
    const groupId = 'group_1';
    final now = DateTime(2026, 5, 13);
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );
    final members = [
      GroupMember(
        id: 'member_1',
        groupId: groupId,
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: now,
      ),
      GroupMember(
        id: 'member_2',
        groupId: groupId,
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: now,
      ),
    ];
    final expense = SharedExpense(
      id: 'expense_1',
      groupId: groupId,
      description: 'Dinner at Beach',
      totalAmountCents: 2500,
      currencyCode: 'USD',
      categoryId: 'food',
      paidByUserId: 'uday',
      splits: [
        SplitEntry(
          id: 's_1',
          sharedExpenseId: 'expense_1',
          userId: 'uday',
          amountCents: 1250,
          createdAt: now,
        ),
        SplitEntry(
          id: 's_2',
          sharedExpenseId: 'expense_1',
          userId: 'rahul',
          amountCents: 1250,
          createdAt: now,
        ),
      ],
      expenseDate: now,
      createdAt: now,
    );
    final summary = BalanceSummary(
      groupId: groupId,
      netBalances: const {'uday': 1250, 'rahul': -1250},
      debts: const [
        DebtEntry(
          fromUserId: 'rahul',
          toUserId: 'uday',
          amountCents: 1250,
          currencyCode: 'USD',
        ),
      ],
      simplifiedDebts: const [
        DebtEntry(
          fromUserId: 'rahul',
          toUserId: 'uday',
          amountCents: 1250,
          currencyCode: 'USD',
        ),
      ],
      totalExpensesCents: 2500,
      totalSettlementsCents: 0,
      calculatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(members)),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value([expense])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => summary),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    // Tap the info outline breakdown button
    final infoButton = find.byTooltip('View debt breakdown');
    expect(infoButton, findsOneWidget);
    await tester.tap(infoButton);
    await tester.pumpAndSettle();

    // Verify explanation sheet opens with breakdown details
    expect(find.text('Settlement Breakdown'), findsOneWidget);
    expect(find.text('Rahul → Uday'), findsOneWidget);
    expect(find.text('Direct Debt'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Dinner at Beach'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Dinner at Beach'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Preserved Group Totals'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Preserved Group Totals'), findsOneWidget);
    expect(find.text('Total Group Spend'), findsOneWidget);
  });

  testWidgets('tapping breakdown icon on completed settlement opens historical breakdown', (
    tester,
  ) async {
    const groupId = 'group_1';
    final now = DateTime(2026, 5, 13);
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );
    final members = [
      GroupMember(
        id: 'member_1',
        groupId: groupId,
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: now,
      ),
      GroupMember(
        id: 'member_2',
        groupId: groupId,
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: now,
      ),
    ];
    final expense = SharedExpense(
      id: 'expense_1',
      groupId: groupId,
      description: 'Dinner at Beach',
      totalAmountCents: 2500,
      currencyCode: 'USD',
      categoryId: 'food',
      paidByUserId: 'uday',
      splits: [
        SplitEntry(
          id: 's_1',
          sharedExpenseId: 'expense_1',
          userId: 'uday',
          amountCents: 1250,
          createdAt: now,
        ),
        SplitEntry(
          id: 's_2',
          sharedExpenseId: 'expense_1',
          userId: 'rahul',
          amountCents: 1250,
          createdAt: now,
        ),
      ],
      expenseDate: now,
      createdAt: now,
    );
    final settlement = Settlement(
      id: 'settlement_1',
      groupId: groupId,
      fromUserId: 'rahul',
      toUserId: 'uday',
      amountCents: 1250,
      currencyCode: 'USD',
      status: SettlementStatus.completed,
      settlementDate: now,
      createdAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(members)),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value([expense])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => _settledSummary(groupId, now)),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value([settlement])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Balances'));
    await tester.pumpAndSettle();

    // Tap the info outline breakdown button on the completed settlement
    final infoButton = find.byTooltip('View settlement breakdown');
    expect(infoButton, findsOneWidget);
    await tester.tap(infoButton);
    await tester.pumpAndSettle();

    // Verify explanation sheet opens with historical settlement breakdown
    expect(find.text('Settlement Breakdown'), findsOneWidget);
    expect(find.text('Rahul → Uday'), findsOneWidget);
    expect(find.text('Direct Debt'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Dinner at Beach'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Dinner at Beach'), findsOneWidget);
    expect(find.text('Total: \$25.00'), findsOneWidget);
  });

  testWidgets('displays mode indicator badge and presents local settlement share option', (
    tester,
  ) async {
    const groupId = 'group_1';
    final now = DateTime(2026, 5, 13);
    final group = Group(
      id: groupId,
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          groupByIdProvider(groupId).overrideWith((ref) => Stream.value(group)),
          groupMembersProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
          groupExpensesProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
          groupBalanceSummaryProvider(
            groupId,
          ).overrideWith((ref) async => _settledSummary(groupId, now)),
          groupSettlementsProvider(
            groupId,
          ).overrideWith((ref) => Stream.value(const [])),
        ],
        child: const MaterialApp(home: GroupDetailScreen(groupId: groupId)),
      ),
    );
    await tester.pumpAndSettle();

    // Verify local mode indicator is visible on screen
    expect(find.text('Local Only (No Egress)'), findsOneWidget);

    // Tap share group button
    final shareButton = find.byTooltip('Share group');
    expect(shareButton, findsOneWidget);
    await tester.tap(shareButton);
    await tester.pumpAndSettle();

    // Verify share choices appear with local summary as primary
    expect(find.text('Share "Goa Trip"'), findsOneWidget);
    expect(find.text('Share Settlement Summary (Local)'), findsOneWidget);
    expect(find.text('Invite to Cloud Sync (Airo Cloud)'), findsOneWidget);
  });
}

BalanceSummary _settledSummary(String groupId, DateTime now) {
  return BalanceSummary(
    groupId: groupId,
    netBalances: const {},
    debts: const [],
    simplifiedDebts: const [],
    totalExpensesCents: 0,
    totalSettlementsCents: 0,
    calculatedAt: now,
  );
}
