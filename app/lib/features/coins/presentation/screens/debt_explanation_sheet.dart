import 'package:core_app_shell/core_app_shell.dart';
import 'package:flutter/material.dart';
import '../../domain/models/debt_explanation.dart';

/// Modal bottom sheet displaying a deterministic breakdown of a simplified debt
/// or recorded settlement.
///
/// Addresses the Reddit user pain ("how come I owe this person money?") by showing:
/// 1. Direct shared expenses between the two members
/// 2. Multi-party intermediary rerouting if debts were simplified
/// 3. Preserved lifetime history totals that persist even after settle-up
class DebtExplanationSheet extends StatelessWidget {
  final DebtExplanation explanation;
  final String fromName;
  final String toName;
  final CurrencyFormatter formatter;

  const DebtExplanationSheet({
    super.key,
    required this.explanation,
    required this.fromName,
    required this.toName,
    required this.formatter,
  });

  /// Displays the explanation sheet as a modal bottom sheet.
  static Future<void> show(
    BuildContext context, {
    required DebtExplanation explanation,
    required String fromName,
    required String toName,
    required CurrencyFormatter formatter,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DebtExplanationSheet(
        explanation: explanation,
        fromName: fromName,
        toName: toName,
        formatter: formatter,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          children: [
            // Drag handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Sheet title and badge
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Settlement Breakdown',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$fromName → $toName',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Chip(
                  label: Text(
                    explanation.isPurelyDirect
                        ? 'Direct Debt'
                        : 'Simplified Multi-Party',
                  ),
                  backgroundColor: explanation.isPurelyDirect
                      ? theme.colorScheme.primaryContainer
                      : theme.colorScheme.secondaryContainer,
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Amount summary card
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      'Total Settle Amount',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      formatter.formatCents(explanation.debt.amountCents),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Divider(),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _StatColumn(
                          label: 'Direct Net',
                          value: formatter.formatCents(explanation.directNetCents),
                        ),
                        _StatColumn(
                          label: 'Simplified Rerouting',
                          value: formatter.formatCents(
                            explanation.transferredFromIntermediariesCents,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Explanation Notes
            if (explanation.explanationNotes.isNotEmpty) ...[
              Text(
                'How This Is Calculated',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                elevation: 0,
                color: theme.colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: explanation.explanationNotes
                        .map(
                          (note) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('• '),
                                Expanded(
                                  child: Text(
                                    note,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Direct Expenses List
            if (explanation.directExpenses.isNotEmpty) ...[
              Text(
                'Direct Shared Expenses (${explanation.directExpenses.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...explanation.directExpenses.map(
                (exp) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    title: Text(exp.description),
                    subtitle: Text(
                      'Total: ${formatter.formatCents(exp.totalExpenseCents)}',
                    ),
                    trailing: Text(
                      formatter.formatCents(exp.userShareCents),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Intermediary Multi-Party Steps
            if (explanation.intermediarySteps.isNotEmpty) ...[
              Text(
                'Consolidated Group Steps',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...explanation.intermediarySteps.map(
                (step) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.3),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      step.narrative,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Preserved Lifetime Group History
            Text(
              'Preserved Group Totals',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'History is retained even after all debts are settled.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: theme.colorScheme.surfaceContainerLow,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _RowItem(
                      label: 'Total Group Spend',
                      value: formatter.formatCents(
                        explanation.totalGroupExpensesCents,
                      ),
                    ),
                    const Divider(height: 16),
                    _RowItem(
                      label: '$fromName Total Paid',
                      value: formatter.formatCents(
                        explanation.fromUserTotalPaidCents,
                      ),
                    ),
                    _RowItem(
                      label: '$fromName Total Share',
                      value: formatter.formatCents(
                        explanation.fromUserTotalShareCents,
                      ),
                    ),
                    const Divider(height: 16),
                    _RowItem(
                      label: '$toName Total Paid',
                      value: formatter.formatCents(
                        explanation.toUserTotalPaidCents,
                      ),
                    ),
                    _RowItem(
                      label: '$toName Total Share',
                      value: formatter.formatCents(
                        explanation.toUserTotalShareCents,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _StatColumn extends StatelessWidget {
  final String label;
  final String value;

  const _StatColumn({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _RowItem extends StatelessWidget {
  final String label;
  final String value;

  const _RowItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: theme.textTheme.bodyMedium),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
