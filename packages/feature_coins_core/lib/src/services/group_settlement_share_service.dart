import '../entities/group.dart';
import '../entities/group_member.dart';
import '../entities/shared_expense.dart';
import '../models/balance_summary.dart';
import '../models/debt_entry.dart';

/// Contract for generating plain-text, zero-egress settlement summaries
/// and reminder messages suitable for sharing via the OS share sheet.
///
/// Implements the Splid-style local guest participation model where
/// recipients do not need accounts, logins, or app installation.
abstract class GroupSettlementShareService {
  /// Generate a comprehensive plain-text summary of group spend and simplified settle-up.
  String generateGroupSummaryMessage({
    required Group group,
    required List<GroupMember> members,
    required BalanceSummary balanceSummary,
    List<SharedExpense> recentExpenses = const [],
  });

  /// Generate a direct settlement reminder message for an individual participant.
  String generateMemberReminderMessage({
    required Group group,
    required DebtEntry debt,
    required String fromUserName,
    required String toUserName,
    List<String> expenseDescriptions = const [],
  });
}

/// Default implementation of [GroupSettlementShareService].
class GroupSettlementShareServiceImpl implements GroupSettlementShareService {
  const GroupSettlementShareServiceImpl();

  @override
  String generateGroupSummaryMessage({
    required Group group,
    required List<GroupMember> members,
    required BalanceSummary balanceSummary,
    List<SharedExpense> recentExpenses = const [],
  }) {
    final buffer = StringBuffer();
    final names = {
      for (final m in members) m.userId: m.displayName,
    };
    final currency = group.defaultCurrencyCode.toUpperCase();

    buffer.writeln('💰 Group Settlement: ${group.name}');
    buffer.writeln('Total Spend: ${_formatAmount(balanceSummary.totalExpensesCents, currency)}');
    buffer.writeln('');

    if (balanceSummary.simplifiedDebts.isEmpty) {
      buffer.writeln('✨ All group debts are fully settled!');
    } else {
      buffer.writeln('Pending Settlements:');
      for (final debt in balanceSummary.simplifiedDebts) {
        final debtor = names[debt.fromUserId] ?? debt.fromUserId;
        final creditor = names[debt.toUserId] ?? debt.toUserId;
        buffer.writeln('• $debtor owes $creditor ${_formatAmount(debt.amountCents, currency)}');
      }
    }

    final activeExpenses = recentExpenses.where((e) => !e.isDeleted).take(5).toList();
    if (activeExpenses.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('Recent Expenses:');
      for (final exp in activeExpenses) {
        final payer = names[exp.paidByUserId] ?? exp.paidByUserId;
        buffer.writeln('• ${exp.description}: ${_formatAmount(exp.totalAmountCents, currency)} (paid by $payer)');
      }
    }

    buffer.writeln('');
    buffer.writeln('Shared via Airo Coins (Local-first, no account required)');

    return buffer.toString().trim();
  }

  @override
  String generateMemberReminderMessage({
    required Group group,
    required DebtEntry debt,
    required String fromUserName,
    required String toUserName,
    List<String> expenseDescriptions = const [],
  }) {
    final buffer = StringBuffer();
    final currency = debt.currencyCode.toUpperCase();

    buffer.writeln('Hey $fromUserName,');
    buffer.writeln('Here is the settle-up for "${group.name}":');
    buffer.writeln('You owe $toUserName ${_formatAmount(debt.amountCents, currency)}');

    if (expenseDescriptions.isNotEmpty) {
      buffer.writeln('');
      buffer.writeln('For:');
      for (final desc in expenseDescriptions) {
        buffer.writeln('• $desc');
      }
    }

    buffer.writeln('');
    buffer.writeln('Shared via Airo Coins');

    return buffer.toString().trim();
  }

  String _formatAmount(int cents, String currencyCode) {
    final formatted = (cents / 100).toStringAsFixed(2);
    switch (currencyCode.toUpperCase()) {
      case 'INR':
        return '₹$formatted';
      case 'USD':
        return '\$$formatted';
      case 'EUR':
        return '€$formatted';
      case 'GBP':
        return '£$formatted';
      default:
        return '$currencyCode $formatted';
    }
  }
}
