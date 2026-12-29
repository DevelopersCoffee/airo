import '../entities/settlement.dart';
import '../entities/shared_expense.dart';

/// Turns a group's expenses and settle-ups into a spreadsheet file.
class GroupCsvExporter {
  const GroupCsvExporter();

  String export({
    required List<SharedExpense> expenses,
    required List<Settlement> settlements,
    required Map<String, String> namesByUserId,
  }) {
    String nameOf(String userId) => namesByUserId[userId] ?? userId;

    final rows = <(DateTime, List<String>)>[
      for (final expense in expenses)
        if (!expense.isDeleted)
          (
            expense.expenseDate,
            [
              'Expense',
              expense.description,
              nameOf(expense.paidByUserId),
              _amount(expense.totalAmountCents),
              expense.currencyCode,
              expense.splits
                  .map((s) => '${nameOf(s.userId)} ${_amount(s.amountCents)}')
                  .join('; '),
              expense.notes ?? '',
            ],
          ),
      for (final settlement in settlements)
        if (settlement.isCompleted)
          (
            settlement.settlementDate,
            [
              'Settlement',
              'Paid to ${nameOf(settlement.toUserId)}',
              nameOf(settlement.fromUserId),
              _amount(settlement.amountCents),
              settlement.currencyCode,
              '',
              settlement.notes ?? '',
            ],
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    return [
      'Date,Type,Description,Paid by,Amount,Currency,Shares,Notes',
      for (final (date, cells) in rows)
        [_date(date), ...cells.map(_cell)].join(','),
    ].join('\r\n');
  }

  static String _amount(int cents) => (cents / 100).toStringAsFixed(2);

  static String _date(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _cell(String value) {
    // A spreadsheet runs text that starts like a formula, and other people
    // name the expenses in a shared group.
    final safe = value.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$value" : value;
    return safe.contains(RegExp('[",\r\n]'))
        ? '"${safe.replaceAll('"', '""')}"'
        : safe;
  }
}
