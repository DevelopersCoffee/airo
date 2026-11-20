import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

void main() {
  group('GroupSettlementShareService', () {
    const service = GroupSettlementShareServiceImpl();
    final now = DateTime(2026, 8, 15);

    final group = Group(
      id: 'grp_1',
      name: 'Goa Trip',
      defaultCurrencyCode: 'USD',
      creatorId: 'uday',
      createdAt: now,
    );

    final members = [
      GroupMember(
        id: 'm1',
        groupId: 'grp_1',
        userId: 'uday',
        displayName: 'Uday',
        joinedAt: now,
      ),
      GroupMember(
        id: 'm2',
        groupId: 'grp_1',
        userId: 'rahul',
        displayName: 'Rahul',
        joinedAt: now,
      ),
      GroupMember(
        id: 'm3',
        groupId: 'grp_1',
        userId: 'priya',
        displayName: 'Priya',
        joinedAt: now,
      ),
    ];

    test('generates comprehensive group summary with debts and recent expenses', () {
      final summary = BalanceSummary(
        groupId: 'grp_1',
        netBalances: const {'uday': 5000, 'rahul': -3000, 'priya': -2000},
        debts: const [
          DebtEntry(fromUserId: 'rahul', toUserId: 'uday', amountCents: 3000, currencyCode: 'USD'),
          DebtEntry(fromUserId: 'priya', toUserId: 'uday', amountCents: 2000, currencyCode: 'USD'),
        ],
        simplifiedDebts: const [
          DebtEntry(fromUserId: 'rahul', toUserId: 'uday', amountCents: 3000, currencyCode: 'USD'),
          DebtEntry(fromUserId: 'priya', toUserId: 'uday', amountCents: 2000, currencyCode: 'USD'),
        ],
        totalExpensesCents: 10000,
        totalSettlementsCents: 0,
        calculatedAt: now,
      );

      final expenses = [
        SharedExpense(
          id: 'e1',
          groupId: 'grp_1',
          description: 'Dinner at Beach',
          totalAmountCents: 6000,
          currencyCode: 'USD',
          categoryId: 'food',
          paidByUserId: 'uday',
          splits: const [],
          expenseDate: now,
          createdAt: now,
        ),
      ];

      final message = service.generateGroupSummaryMessage(
        group: group,
        members: members,
        balanceSummary: summary,
        recentExpenses: expenses,
      );

      expect(message, contains('Group Settlement: Goa Trip'));
      expect(message, contains(r'Total Spend: $100.00'));
      expect(message, contains(r'• Rahul owes Uday $30.00'));
      expect(message, contains(r'• Priya owes Uday $20.00'));
      expect(message, contains(r'• Dinner at Beach: $60.00 (paid by Uday)'));
      expect(message, contains('no account required'));
    });

    test('generates settled notice when all debts are cleared', () {
      final summary = BalanceSummary(
        groupId: 'grp_1',
        netBalances: const {},
        debts: const [],
        simplifiedDebts: const [],
        totalExpensesCents: 5000,
        totalSettlementsCents: 5000,
        calculatedAt: now,
      );

      final message = service.generateGroupSummaryMessage(
        group: group,
        members: members,
        balanceSummary: summary,
      );

      expect(message, contains('All group debts are fully settled!'));
      expect(message, contains(r'Total Spend: $50.00'));
    });

    test('generates direct member reminder message', () {
      const debt = DebtEntry(
        fromUserId: 'rahul',
        toUserId: 'uday',
        amountCents: 1250,
        currencyCode: 'USD',
      );

      final message = service.generateMemberReminderMessage(
        group: group,
        debt: debt,
        fromUserName: 'Rahul',
        toUserName: 'Uday',
        expenseDescriptions: ['Dinner at Beach', 'Cab ride'],
      );

      expect(message, contains('Hey Rahul,'));
      expect(message, contains('Here is the settle-up for "Goa Trip":'));
      expect(message, contains(r'You owe Uday $12.50'));
      expect(message, contains('• Dinner at Beach'));
      expect(message, contains('• Cab ride'));
    });
  });
}
