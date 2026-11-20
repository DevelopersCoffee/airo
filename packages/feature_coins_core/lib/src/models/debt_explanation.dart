import 'package:equatable/equatable.dart';
import 'debt_entry.dart';

/// Itemized breakdown of an expense share contributing to a balance.
class ExpenseShareBreakdown extends Equatable {
  final String expenseId;
  final String description;
  final int totalExpenseCents;
  final String paidByUserId;
  final int userShareCents;
  final DateTime expenseDate;
  final bool isDirect;

  const ExpenseShareBreakdown({
    required this.expenseId,
    required this.description,
    required this.totalExpenseCents,
    required this.paidByUserId,
    required this.userShareCents,
    required this.expenseDate,
    required this.isDirect,
  });

  double get totalExpense => totalExpenseCents / 100;
  double get userShare => userShareCents / 100;

  @override
  List<Object?> get props => [
    expenseId,
    description,
    totalExpenseCents,
    paidByUserId,
    userShareCents,
    expenseDate,
    isDirect,
  ];
}

/// A step in a simplified multi-party debt chain.
class IntermediaryChainStep extends Equatable {
  final String debtorUserId;
  final String creditorUserId;
  final String intermediaryUserId;
  final int amountCents;
  final String narrative;

  const IntermediaryChainStep({
    required this.debtorUserId,
    required this.creditorUserId,
    required this.intermediaryUserId,
    required this.amountCents,
    required this.narrative,
  });

  double get amount => amountCents / 100;

  @override
  List<Object?> get props => [
    debtorUserId,
    creditorUserId,
    intermediaryUserId,
    amountCents,
    narrative,
  ];
}

/// Comprehensive, explainable breakdown of why a simplified debt exists.
///
/// Designed to resolve user opacity complaints ("why do I owe this person?")
/// without any LLM dependency, fully deterministic, and preserved after settle-up.
class DebtExplanation extends Equatable {
  final DebtEntry debt;
  final List<ExpenseShareBreakdown> directExpenses;
  final int directOwedByDebtorCents;
  final int directOwedByCreditorCents;
  final int directNetCents;
  final List<ExpenseShareBreakdown> debtorGroupExpenses;
  final List<ExpenseShareBreakdown> creditorGroupExpenses;
  final List<IntermediaryChainStep> intermediarySteps;
  final int transferredFromIntermediariesCents;
  final List<String> explanationNotes;

  // Preserved lifetime history totals
  final int totalGroupExpensesCents;
  final int fromUserTotalPaidCents;
  final int fromUserTotalShareCents;
  final int toUserTotalPaidCents;
  final int toUserTotalShareCents;

  const DebtExplanation({
    required this.debt,
    required this.directExpenses,
    required this.directOwedByDebtorCents,
    required this.directOwedByCreditorCents,
    required this.directNetCents,
    required this.debtorGroupExpenses,
    required this.creditorGroupExpenses,
    required this.intermediarySteps,
    required this.transferredFromIntermediariesCents,
    required this.explanationNotes,
    required this.totalGroupExpensesCents,
    required this.fromUserTotalPaidCents,
    required this.fromUserTotalShareCents,
    required this.toUserTotalPaidCents,
    required this.toUserTotalShareCents,
  });

  double get directNet => directNetCents / 100;
  double get transferredFromIntermediaries =>
      transferredFromIntermediariesCents / 100;
  double get totalGroupExpenses => totalGroupExpensesCents / 100;

  int get fromUserNetBalanceCents =>
      fromUserTotalPaidCents - fromUserTotalShareCents;
  int get toUserNetBalanceCents =>
      toUserTotalPaidCents - toUserTotalShareCents;

  bool get isPurelyDirect =>
      transferredFromIntermediariesCents == 0 && directNetCents > 0;

  @override
  List<Object?> get props => [
    debt,
    directExpenses,
    directOwedByDebtorCents,
    directOwedByCreditorCents,
    directNetCents,
    debtorGroupExpenses,
    creditorGroupExpenses,
    intermediarySteps,
    transferredFromIntermediariesCents,
    explanationNotes,
    totalGroupExpensesCents,
    fromUserTotalPaidCents,
    fromUserTotalShareCents,
    toUserTotalPaidCents,
    toUserTotalShareCents,
  ];
}
