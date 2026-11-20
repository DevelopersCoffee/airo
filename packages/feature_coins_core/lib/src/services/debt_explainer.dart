import '../entities/settlement.dart';
import '../entities/shared_expense.dart';
import '../models/debt_entry.dart';
import '../models/debt_explanation.dart';

/// Service contract for generating deterministic explainability breakdowns
/// of simplified debts and historical settlements.
abstract class DebtExplainer {
  /// Explains why a simplified debt exists, detailing direct expenses,
  /// offsets, and multi-party rerouting.
  DebtExplanation explainDebt({
    required DebtEntry debt,
    required List<SharedExpense> expenses,
    List<Settlement> settlements = const [],
    Map<String, String> userNames = const {},
  });

  /// Explains a recorded or completed settlement, preserving historical
  /// context even after balances are zeroed out.
  DebtExplanation explainSettlement({
    required Settlement settlement,
    required List<SharedExpense> expenses,
    List<Settlement> previousSettlements = const [],
    Map<String, String> userNames = const {},
  });
}

/// Default deterministic implementation of [DebtExplainer].
class DebtExplainerImpl implements DebtExplainer {
  const DebtExplainerImpl();

  @override
  DebtExplanation explainDebt({
    required DebtEntry debt,
    required List<SharedExpense> expenses,
    List<Settlement> settlements = const [],
    Map<String, String> userNames = const {},
  }) {
    final activeExpenses = expenses.where((e) => !e.isDeleted).toList();

    var totalGroupExpensesCents = 0;
    final paidTotals = <String, int>{};
    final shareTotals = <String, int>{};

    final directExpenses = <ExpenseShareBreakdown>[];
    var directOwedByDebtorCents = 0;
    var directOwedByCreditorCents = 0;

    final debtorGroupExpenses = <ExpenseShareBreakdown>[];
    final creditorGroupExpenses = <ExpenseShareBreakdown>[];

    for (final exp in activeExpenses) {
      totalGroupExpensesCents += exp.totalAmountCents;
      paidTotals[exp.paidByUserId] =
          (paidTotals[exp.paidByUserId] ?? 0) + exp.totalAmountCents;

      for (final split in exp.splits) {
        shareTotals[split.userId] =
            (shareTotals[split.userId] ?? 0) + split.amountCents;

        // Check direct transactions between debtor and creditor
        if (exp.paidByUserId == debt.toUserId &&
            split.userId == debt.fromUserId) {
          directOwedByDebtorCents += split.amountCents;
          directExpenses.add(
            ExpenseShareBreakdown(
              expenseId: exp.id,
              description: exp.description,
              totalExpenseCents: exp.totalAmountCents,
              paidByUserId: exp.paidByUserId,
              userShareCents: split.amountCents,
              expenseDate: exp.expenseDate,
              isDirect: true,
            ),
          );
        } else if (exp.paidByUserId == debt.fromUserId &&
            split.userId == debt.toUserId) {
          directOwedByCreditorCents += split.amountCents;
          directExpenses.add(
            ExpenseShareBreakdown(
              expenseId: exp.id,
              description: exp.description,
              totalExpenseCents: exp.totalAmountCents,
              paidByUserId: exp.paidByUserId,
              userShareCents: split.amountCents,
              expenseDate: exp.expenseDate,
              isDirect: true,
            ),
          );
        } else if (split.userId == debt.fromUserId &&
            exp.paidByUserId != debt.fromUserId &&
            exp.paidByUserId != debt.toUserId) {
          // Debtor owed a third party
          debtorGroupExpenses.add(
            ExpenseShareBreakdown(
              expenseId: exp.id,
              description: exp.description,
              totalExpenseCents: exp.totalAmountCents,
              paidByUserId: exp.paidByUserId,
              userShareCents: split.amountCents,
              expenseDate: exp.expenseDate,
              isDirect: false,
            ),
          );
        } else if (exp.paidByUserId == debt.toUserId &&
            split.userId != debt.fromUserId &&
            split.userId != debt.toUserId) {
          // Creditor paid for third parties
          creditorGroupExpenses.add(
            ExpenseShareBreakdown(
              expenseId: exp.id,
              description: exp.description,
              totalExpenseCents: exp.totalAmountCents,
              paidByUserId: exp.paidByUserId,
              userShareCents: split.amountCents,
              expenseDate: exp.expenseDate,
              isDirect: false,
            ),
          );
        }
      }
    }

    final directNetCents = directOwedByDebtorCents - directOwedByCreditorCents;
    final int transferredFromIntermediariesCents;
    if (debt.amountCents > directNetCents) {
      transferredFromIntermediariesCents =
          debt.amountCents - (directNetCents > 0 ? directNetCents : 0);
    } else {
      transferredFromIntermediariesCents = 0;
    }

    final debtorName = userNames[debt.fromUserId] ?? debt.fromUserId;
    final creditorName = userNames[debt.toUserId] ?? debt.toUserId;

    // Detect intermediary chains
    final intermediarySteps = <IntermediaryChainStep>[];
    for (final dExp in debtorGroupExpenses) {
      final midUserId = dExp.paidByUserId;
      final midName = userNames[midUserId] ?? midUserId;

      // Find if creditor paid for this intermediate user
      final match = creditorGroupExpenses.where(
        (cExp) => activeExpenses.any(
          (e) =>
              e.id == cExp.expenseId &&
              e.splits.any((s) => s.userId == midUserId),
        ),
      );

      if (match.isNotEmpty) {
        intermediarySteps.add(
          IntermediaryChainStep(
            debtorUserId: debt.fromUserId,
            creditorUserId: debt.toUserId,
            intermediaryUserId: midUserId,
            amountCents: dExp.userShareCents,
            narrative:
                '$debtorName owed $midName ${_formatAmount(dExp.userShareCents, debt.currencyCode)} for "${dExp.description}", and $midName owed $creditorName. Minimized to direct settlement.',
          ),
        );
      }
    }

    // Generate readable narrative notes
    final notes = <String>[];
    if (directExpenses.isEmpty) {
      notes.add(
        'No direct shared expenses between $debtorName and $creditorName. This payment is routed directly to settle multi-party group debts with minimum transactions.',
      );
    } else {
      if (directOwedByCreditorCents > 0) {
        notes.add(
          '$creditorName paid ${_formatAmount(directOwedByDebtorCents, debt.currencyCode)} for $debtorName, partially offset by ${_formatAmount(directOwedByCreditorCents, debt.currencyCode)} paid by $debtorName for $creditorName (net direct: ${_formatAmount(directNetCents, debt.currencyCode)}).',
        );
      } else {
        notes.add(
          '$creditorName paid ${_formatAmount(directOwedByDebtorCents, debt.currencyCode)} directly across ${directExpenses.length} shared expense(s).',
        );
      }
    }

    if (transferredFromIntermediariesCents > 0) {
      notes.add(
        "Includes ${_formatAmount(transferredFromIntermediariesCents, debt.currencyCode)} rerouted through debt simplification to settle $debtorName's balance to other members directly with $creditorName.",
      );
    }

    final fromPaid = paidTotals[debt.fromUserId] ?? 0;
    final fromShare = shareTotals[debt.fromUserId] ?? 0;
    final toPaid = paidTotals[debt.toUserId] ?? 0;
    final toShare = shareTotals[debt.toUserId] ?? 0;

    notes.add(
      'Group history: $debtorName paid ${_formatAmount(fromPaid, debt.currencyCode)} total (share ${_formatAmount(fromShare, debt.currencyCode)}). $creditorName paid ${_formatAmount(toPaid, debt.currencyCode)} total (share ${_formatAmount(toShare, debt.currencyCode)}).',
    );

    return DebtExplanation(
      debt: debt,
      directExpenses: directExpenses,
      directOwedByDebtorCents: directOwedByDebtorCents,
      directOwedByCreditorCents: directOwedByCreditorCents,
      directNetCents: directNetCents,
      debtorGroupExpenses: debtorGroupExpenses,
      creditorGroupExpenses: creditorGroupExpenses,
      intermediarySteps: intermediarySteps,
      transferredFromIntermediariesCents: transferredFromIntermediariesCents,
      explanationNotes: notes,
      totalGroupExpensesCents: totalGroupExpensesCents,
      fromUserTotalPaidCents: fromPaid,
      fromUserTotalShareCents: fromShare,
      toUserTotalPaidCents: toPaid,
      toUserTotalShareCents: toShare,
    );
  }

  @override
  DebtExplanation explainSettlement({
    required Settlement settlement,
    required List<SharedExpense> expenses,
    List<Settlement> previousSettlements = const [],
    Map<String, String> userNames = const {},
  }) {
    final debt = DebtEntry(
      fromUserId: settlement.fromUserId,
      toUserId: settlement.toUserId,
      amountCents: settlement.amountCents,
      currencyCode: settlement.currencyCode,
    );

    return explainDebt(
      debt: debt,
      expenses: expenses,
      settlements: previousSettlements,
      userNames: userNames,
    );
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
