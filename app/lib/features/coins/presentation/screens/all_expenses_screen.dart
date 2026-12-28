import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/expense_providers.dart';
import '../widgets/expense_card.dart';
import 'add_expense_screen.dart';

/// Every saved expense, newest first. Tap one to change or delete it.
class AllExpensesScreen extends ConsumerWidget {
  const AllExpensesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expenses = ref.watch(allExpensesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('All expenses')),
      body: expenses.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: FilledButton(
            onPressed: () => ref.invalidate(allExpensesProvider),
            child: const Text('Could not load expenses. Retry'),
          ),
        ),
        data: (transactions) => transactions.isEmpty
            ? const Center(child: Text('No expenses yet'))
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: transactions.length,
                itemBuilder: (context, index) => ExpenseCard(
                  transaction: transactions[index],
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          AddExpenseScreen(expense: transactions[index]),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
