import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('writes expenses and settlements by date, with safe cells', () {
    final day = DateTime(2026, 5, 13);
    final csv = const GroupCsvExporter().export(
      namesByUserId: const {'a': 'Asha', 'r': 'Rahul'},
      settlements: [
        Settlement(
          id: 's',
          groupId: 'g',
          fromUserId: 'r',
          toUserId: 'a',
          amountCents: 1200,
          status: SettlementStatus.completed,
          settlementDate: day.add(const Duration(days: 1)),
          createdAt: day,
        ),
      ],
      expenses: [
        SharedExpense(
          id: 'e',
          groupId: 'g',
          description: '=HYPERLINK("x"), dinner',
          totalAmountCents: 2400,
          categoryId: 'food',
          paidByUserId: 'a',
          splits: [
            for (final user in ['a', 'r'])
              SplitEntry(
                id: user,
                sharedExpenseId: 'e',
                userId: user,
                amountCents: 1200,
                createdAt: day,
              ),
          ],
          expenseDate: day,
          createdAt: day,
        ),
      ],
    );

    expect(csv.split('\r\n'), [
      'Date,Type,Description,Paid by,Amount,Currency,Shares,Notes',
      '2026-05-13,Expense,"\'=HYPERLINK(""x""), dinner",Asha,24.00,INR,'
          'Asha 12.00; Rahul 12.00,',
      '2026-05-14,Settlement,Paid to Asha,Rahul,12.00,INR,,',
    ]);
  });
}
