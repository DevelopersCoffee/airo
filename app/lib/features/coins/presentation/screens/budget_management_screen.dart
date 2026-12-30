import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers/coins_currency_provider.dart';
import '../../domain/models/budget_status.dart';
import '../../application/providers/budget_providers.dart';
import 'add_budget_screen.dart';

/// Budget Management Screen
///
/// Screen for viewing and managing budgets:
/// - List of all budgets with progress
/// - Add/edit budget functionality
/// - Budget alerts settings
///
/// Phase: 1 (Foundation)
/// See: docs/features/coins/UI_WIREFRAMES.md (Screen 4)
class BudgetManagementScreen extends ConsumerWidget {
  const BudgetManagementScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budgetsAsync = ref.watch(allBudgetStatusProvider);

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Budgets'),
        actions: kIsWeb
            ? null
            : [
                IconButton(
                  icon: const Icon(Icons.add),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const AddBudgetScreen()),
                  ),
                ),
              ],
      ),
      body: budgetsAsync.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text('Error: $error'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => ref
                  ..invalidate(activeBudgetsProvider)
                  ..invalidate(allBudgetStatusProvider),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
        data: (budgets) {
          if (budgets.isEmpty) {
            return const _EmptyBudgetsView();
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: budgets.length,
            itemBuilder: (context, index) {
              return _BudgetCard(status: budgets[index]);
            },
          );
        },
      ),
      floatingActionButton: kIsWeb
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('add_budget_fab_button'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AddBudgetScreen()),
              ),
              icon: const Icon(Icons.add),
              label: const Text('Add Budget'),
            ),
    );
  }
}

class _EmptyBudgetsView extends StatelessWidget {
  const _EmptyBudgetsView();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.pie_chart_outline,
              size: 80,
              color: Theme.of(context).colorScheme.secondary,
            ),
            const SizedBox(height: 24),
            Text(
              kIsWeb ? 'Budgets for web are coming soon' : 'No budgets yet',
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              kIsWeb
                  ? 'Your dashboard can still track spending today. Budget persistence needs the web storage backend before it can save rules here.'
                  : 'Set up budgets to track your spending and see your daily safe-to-spend amount.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: kIsWeb
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const AddBudgetScreen(),
                      ),
                    ),
              icon: Icon(kIsWeb ? Icons.lock_clock : Icons.add),
              label: Text(kIsWeb ? 'Storage Backend Pending' : 'Create Budget'),
            ),
          ],
        ),
      ),
    );
  }
}

class _BudgetCard extends ConsumerWidget {
  final BudgetStatus status;
  const _BudgetCard({required this.status});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formatter = ref.watch(coinsCurrencyFormatterProvider);
    final budget = status.budget;
    final percentUsed = status.percentUsed.round();
    final progressColor = status.isOverBudget
        ? Colors.red
        : status.isWarning
        ? Colors.orange
        : Colors.green;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _edit(context),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      budget.displayName,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Budget options',
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'edit', child: Text('Edit')),
                      const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete'),
                      ),
                    ],
                    onSelected: (value) => value == 'edit'
                        ? _edit(context)
                        : _confirmDelete(context, ref),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: (status.percentUsed / 100).clamp(0.0, 1.0),
                  semanticsLabel: '${budget.displayName} budget used',
                  minHeight: 8,
                  backgroundColor: Colors.grey[200],
                  valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 12,
                  children: [
                    Text(
                      '${formatter.formatCents(status.spentCents)} spent ($percentUsed%)',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    Text(
                      '${formatter.formatCents(budget.limitCents)} limit',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              if (status.isOverBudget)
                Text(
                  '${formatter.formatCents(status.overBudgetCents)} over budget',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              Text(
                budget.period.displayName,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: Theme.of(context).colorScheme.secondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _edit(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AddBudgetScreen(budget: status.budget)),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(budgetRepositoryProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete the ${status.budget.displayName} budget?'),
        content: const Text('Your expenses stay. Only the limit is removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final result = await repository.delete(status.budget.id);
    messenger.showSnackBar(
      SnackBar(content: Text(result.error ?? 'Budget deleted')),
    );
  }
}
