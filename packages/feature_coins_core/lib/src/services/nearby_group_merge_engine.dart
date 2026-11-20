import '../models/nearby_sync_models.dart';

/// Pure deterministic merge engine for offline Nearby Sync (ADR 0028).
///
/// Invariant: Money must never be silently reconciled. Concurrent edits to
/// financial terms (amounts, splits, payers) are explicitly surfaced as conflicts
/// rather than silently overwritten.
class NearbyGroupMergeEngine {
  const NearbyGroupMergeEngine();

  NearbyMergeResult merge({
    required NearbySyncPayload local,
    required NearbySyncPayload incoming,
  }) {
    if (local.groupId != incoming.groupId) {
      throw ArgumentError(
        'Cannot merge ledgers from differing groups: ${local.groupId} vs ${incoming.groupId}',
      );
    }

    // 1. Merge members (union by userId)
    final memberMap = <String, NearbyGroupMember>{};
    for (final member in local.members) {
      memberMap[member.userId] = member;
    }
    for (final member in incoming.members) {
      if (!memberMap.containsKey(member.userId)) {
        memberMap[member.userId] = member;
      }
    }
    final mergedMembers = memberMap.values.toList()
      ..sort((a, b) => a.joinedAt.compareTo(b.joinedAt));

    // 2. Merge expenses
    final localExpenseMap = <String, NearbySharedExpense>{
      for (final e in local.expenses) e.id: e,
    };
    final incomingExpenseMap = <String, NearbySharedExpense>{
      for (final e in incoming.expenses) e.id: e,
    };

    final mergedExpenses = <NearbySharedExpense>[];
    final conflicts = <AiroExpenseConflict>[];
    var newExpensesCount = 0;
    var updatedExpensesCount = 0;

    // Process all local expenses
    for (final localExp in local.expenses) {
      final incomingExp = incomingExpenseMap[localExp.id];

      if (incomingExp == null) {
        // Only exists locally
        mergedExpenses.add(localExp);
        continue;
      }

      // Exists on both sides -> check for conflicts or updates
      if (_hasFinancialConflict(localExp, incomingExp)) {
        // Flag conflict: Money must never be silently reconciled
        conflicts.add(
          AiroExpenseConflict(
            expenseId: localExp.id,
            description: localExp.description,
            localExpense: localExp,
            incomingExpense: incomingExp,
            reason: _describeConflictReason(localExp, incomingExp),
          ),
        );
        // Retain local state as baseline until user resolves
        mergedExpenses.add(localExp);
      } else {
        // Financial terms are identical -> resolve metadata by latest timestamp
        final localTime = localExp.updatedAt ?? localExp.createdAt;
        final incomingTime = incomingExp.updatedAt ?? incomingExp.createdAt;

        // Deletion rule: deletion wins only if deleted after the other's update
        final effectiveDeleted = localExp.isDeleted || incomingExp.isDeleted;

        if (incomingTime.isAfter(localTime)) {
          mergedExpenses.add(
            NearbySharedExpense(
              id: incomingExp.id,
              groupId: incomingExp.groupId,
              description: incomingExp.description,
              totalAmountCents: incomingExp.totalAmountCents,
              currencyCode: incomingExp.currencyCode,
              paidByUserId: incomingExp.paidByUserId,
              splits: incomingExp.splits,
              expenseDate: incomingExp.expenseDate,
              isDeleted: effectiveDeleted,
              createdAt: localExp.createdAt,
              updatedAt: incomingExp.updatedAt ?? incomingTime,
              notes: incomingExp.notes ?? localExp.notes,
            ),
          );
          updatedExpensesCount++;
        } else {
          mergedExpenses.add(
            NearbySharedExpense(
              id: localExp.id,
              groupId: localExp.groupId,
              description: localExp.description,
              totalAmountCents: localExp.totalAmountCents,
              currencyCode: localExp.currencyCode,
              paidByUserId: localExp.paidByUserId,
              splits: localExp.splits,
              expenseDate: localExp.expenseDate,
              isDeleted: effectiveDeleted,
              createdAt: localExp.createdAt,
              updatedAt: localExp.updatedAt,
              notes: localExp.notes ?? incomingExp.notes,
            ),
          );
        }
      }
    }

    // Process incoming expenses that are not present locally (new appends)
    for (final incomingExp in incoming.expenses) {
      if (!localExpenseMap.containsKey(incomingExp.id)) {
        mergedExpenses.add(incomingExp);
        newExpensesCount++;
      }
    }

    // Sort merged expenses by date (newest first)
    mergedExpenses.sort((a, b) => b.expenseDate.compareTo(a.expenseDate));

    return NearbyMergeResult(
      groupId: local.groupId,
      mergedMembers: mergedMembers,
      mergedExpenses: mergedExpenses,
      conflicts: conflicts,
      newExpensesCount: newExpensesCount,
      updatedExpensesCount: updatedExpensesCount,
    );
  }

  bool _hasFinancialConflict(
    NearbySharedExpense local,
    NearbySharedExpense incoming,
  ) {
    if (local.totalAmountCents != incoming.totalAmountCents) return true;
    if (local.paidByUserId != incoming.paidByUserId) return true;
    if (local.currencyCode != incoming.currencyCode) return true;

    // Compare split allocations
    if (local.splits.length != incoming.splits.length) return true;
    final incomingSplitsByUser = <String, int>{
      for (final s in incoming.splits) s.userId: s.amountCents,
    };
    for (final localSplit in local.splits) {
      final incomingAmount = incomingSplitsByUser[localSplit.userId];
      if (incomingAmount == null || incomingAmount != localSplit.amountCents) {
        return true;
      }
    }

    return false;
  }

  String _describeConflictReason(
    NearbySharedExpense local,
    NearbySharedExpense incoming,
  ) {
    final reasons = <String>[];
    if (local.totalAmountCents != incoming.totalAmountCents) {
      reasons.add(
        'Amount mismatch: ${local.totalAmountCents / 100} vs ${incoming.totalAmountCents / 100}',
      );
    }
    if (local.paidByUserId != incoming.paidByUserId) {
      reasons.add(
        'Payer mismatch: ${local.paidByUserId} vs ${incoming.paidByUserId}',
      );
    }
    if (local.currencyCode != incoming.currencyCode) {
      reasons.add(
        'Currency mismatch: ${local.currencyCode} vs ${incoming.currencyCode}',
      );
    }
    if (reasons.isEmpty) {
      reasons.add('Split allocations modified concurrently');
    }
    return reasons.join(', ');
  }
}
