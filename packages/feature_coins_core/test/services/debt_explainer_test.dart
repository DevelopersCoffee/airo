import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

void main() {
  group('DebtExplainer', () {
    const explainer = DebtExplainerImpl();
    final now = DateTime(2026, 8, 15, 19, 30);

    test('explains direct bilateral expense clearly', () {
      final expenses = [
        SharedExpense(
          id: 'exp_1',
          groupId: 'grp_1',
          description: 'Dinner at Olive',
          totalAmountCents: 10000,
          currencyCode: 'USD',
          categoryId: 'food',
          paidByUserId: 'alice',
          splits: [
            SplitEntry(
              id: 's_1',
              sharedExpenseId: 'exp_1',
              userId: 'alice',
              amountCents: 5000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_2',
              sharedExpenseId: 'exp_1',
              userId: 'bob',
              amountCents: 5000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
      ];

      const debt = DebtEntry(
        fromUserId: 'bob',
        toUserId: 'alice',
        amountCents: 5000,
        currencyCode: 'USD',
      );

      final explanation = explainer.explainDebt(
        debt: debt,
        expenses: expenses,
        userNames: {'alice': 'Alice', 'bob': 'Bob'},
      );

      expect(explanation.isPurelyDirect, isTrue);
      expect(explanation.directExpenses.length, 1);
      expect(explanation.directExpenses.first.description, 'Dinner at Olive');
      expect(explanation.directOwedByDebtorCents, 5000);
      expect(explanation.directOwedByCreditorCents, 0);
      expect(explanation.directNetCents, 5000);
      expect(explanation.transferredFromIntermediariesCents, 0);
      expect(explanation.totalGroupExpensesCents, 10000);
      expect(explanation.fromUserTotalPaidCents, 0);
      expect(explanation.fromUserTotalShareCents, 5000);
      expect(explanation.toUserTotalPaidCents, 10000);
      expect(explanation.toUserTotalShareCents, 5000);
      expect(explanation.explanationNotes.any((n) => n.contains(r'Alice paid $50.00 directly')), isTrue);
    });

    test('explains direct offsetting expenses between two users', () {
      final expenses = [
        SharedExpense(
          id: 'exp_1',
          groupId: 'grp_1',
          description: 'Dinner',
          totalAmountCents: 10000,
          currencyCode: 'USD',
          categoryId: 'food',
          paidByUserId: 'alice',
          splits: [
            SplitEntry(
              id: 's_1',
              sharedExpenseId: 'exp_1',
              userId: 'alice',
              amountCents: 5000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_2',
              sharedExpenseId: 'exp_1',
              userId: 'bob',
              amountCents: 5000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
        SharedExpense(
          id: 'exp_2',
          groupId: 'grp_1',
          description: 'Cab ride',
          totalAmountCents: 2000,
          currencyCode: 'USD',
          categoryId: 'transport',
          paidByUserId: 'bob',
          splits: [
            SplitEntry(
              id: 's_3',
              sharedExpenseId: 'exp_2',
              userId: 'alice',
              amountCents: 1000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_4',
              sharedExpenseId: 'exp_2',
              userId: 'bob',
              amountCents: 1000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
      ];

      const debt = DebtEntry(
        fromUserId: 'bob',
        toUserId: 'alice',
        amountCents: 4000,
        currencyCode: 'USD',
      );

      final explanation = explainer.explainDebt(
        debt: debt,
        expenses: expenses,
        userNames: {'alice': 'Alice', 'bob': 'Bob'},
      );

      expect(explanation.directExpenses.length, 2);
      expect(explanation.directOwedByDebtorCents, 5000);
      expect(explanation.directOwedByCreditorCents, 1000);
      expect(explanation.directNetCents, 4000);
      expect(explanation.transferredFromIntermediariesCents, 0);
      expect(explanation.isPurelyDirect, isTrue);
      expect(
        explanation.explanationNotes.any(
          (n) => n.contains('partially offset by'),
        ),
        isTrue,
      );
    });

    test('explains multi-party simplified routing when skipping intermediary', () {
      // Bob owes Charlie $30 for Groceries
      // Charlie owes Alice $30 for Lunch
      // Simplified: Bob owes Alice $30
      final expenses = [
        SharedExpense(
          id: 'exp_1',
          groupId: 'grp_1',
          description: 'Lunch',
          totalAmountCents: 6000,
          currencyCode: 'USD',
          categoryId: 'food',
          paidByUserId: 'alice',
          splits: [
            SplitEntry(
              id: 's_1',
              sharedExpenseId: 'exp_1',
              userId: 'alice',
              amountCents: 3000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_2',
              sharedExpenseId: 'exp_1',
              userId: 'charlie',
              amountCents: 3000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
        SharedExpense(
          id: 'exp_2',
          groupId: 'grp_1',
          description: 'Groceries',
          totalAmountCents: 6000,
          currencyCode: 'USD',
          categoryId: 'groceries',
          paidByUserId: 'charlie',
          splits: [
            SplitEntry(
              id: 's_3',
              sharedExpenseId: 'exp_2',
              userId: 'charlie',
              amountCents: 3000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_4',
              sharedExpenseId: 'exp_2',
              userId: 'bob',
              amountCents: 3000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
      ];

      const debt = DebtEntry(
        fromUserId: 'bob',
        toUserId: 'alice',
        amountCents: 3000,
        currencyCode: 'USD',
      );

      final explanation = explainer.explainDebt(
        debt: debt,
        expenses: expenses,
        userNames: {'alice': 'Alice', 'bob': 'Bob', 'charlie': 'Charlie'},
      );

      expect(explanation.isPurelyDirect, isFalse);
      expect(explanation.directExpenses.isEmpty, isTrue);
      expect(explanation.directNetCents, 0);
      expect(explanation.transferredFromIntermediariesCents, 3000);
      expect(explanation.debtorGroupExpenses.length, 1);
      expect(explanation.debtorGroupExpenses.first.description, 'Groceries');
      expect(explanation.intermediarySteps.length, 1);
      expect(explanation.intermediarySteps.first.intermediaryUserId, 'charlie');
      expect(
        explanation.intermediarySteps.first.narrative,
        contains(r'Bob owed Charlie $30.00 for "Groceries"'),
      );
      expect(
        explanation.explanationNotes.any((n) => n.contains('No direct shared expenses')),
        isTrue,
      );
    });

    test('preserves lifetime group history and explains recorded settlement', () {
      final expenses = [
        SharedExpense(
          id: 'exp_1',
          groupId: 'grp_1',
          description: 'Hotel stay',
          totalAmountCents: 50000,
          categoryId: 'travel',
          paidByUserId: 'alice',
          splits: [
            SplitEntry(
              id: 's_1',
              sharedExpenseId: 'exp_1',
              userId: 'alice',
              amountCents: 25000,
              createdAt: now,
            ),
            SplitEntry(
              id: 's_2',
              sharedExpenseId: 'exp_1',
              userId: 'bob',
              amountCents: 25000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          createdAt: now,
        ),
      ];

      final settlement = Settlement(
        id: 'settle_1',
        groupId: 'grp_1',
        fromUserId: 'bob',
        toUserId: 'alice',
        amountCents: 25000,
        status: SettlementStatus.completed,
        settlementDate: now,
        createdAt: now,
      );

      final explanation = explainer.explainSettlement(
        settlement: settlement,
        expenses: expenses,
        userNames: {'alice': 'Alice', 'bob': 'Bob'},
      );

      expect(explanation.totalGroupExpensesCents, 50000);
      expect(explanation.totalGroupExpenses, 500.0);
      expect(explanation.fromUserTotalPaidCents, 0);
      expect(explanation.fromUserTotalShareCents, 25000);
      expect(explanation.toUserTotalPaidCents, 50000);
      expect(explanation.toUserTotalShareCents, 25000);
      expect(explanation.directNetCents, 25000);
      expect(explanation.isPurelyDirect, isTrue);
    });

    test('ignores deleted expenses in explanation calculations', () {
      final expenses = [
        SharedExpense(
          id: 'exp_deleted',
          groupId: 'grp_1',
          description: 'Cancelled flight',
          totalAmountCents: 40000,
          currencyCode: 'USD',
          categoryId: 'travel',
          paidByUserId: 'alice',
          splits: [
            SplitEntry(
              id: 's_del',
              sharedExpenseId: 'exp_deleted',
              userId: 'bob',
              amountCents: 40000,
              createdAt: now,
            ),
          ],
          expenseDate: now,
          isDeleted: true,
          createdAt: now,
        ),
      ];

      const debt = DebtEntry(
        fromUserId: 'bob',
        toUserId: 'alice',
        amountCents: 0,
        currencyCode: 'USD',
      );

      final explanation = explainer.explainDebt(
        debt: debt,
        expenses: expenses,
      );

      expect(explanation.totalGroupExpensesCents, 0);
      expect(explanation.directExpenses, isEmpty);
      expect(explanation.directNetCents, 0);
    });
  });
}
