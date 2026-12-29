import 'dart:async';

import 'package:airo_app/features/coins/application/providers/budget_providers.dart';
import 'package:airo_app/features/coins/application/providers/coins_currency_provider.dart';
import 'package:airo_app/features/coins/application/providers/expense_providers.dart';
import 'package:airo_app/features/coins/presentation/screens/all_expenses_screen.dart';
import 'package:airo_app/features/coins/presentation/screens/budget_management_screen.dart';
import 'package:core_app_shell/core_app_shell.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.now();
  late _Transactions transactions;
  late _Budgets budgets;

  setUp(() {
    transactions = _Transactions([
      Transaction(
        id: 't1',
        description: 'Dinner',
        amountCents: -42000,
        type: TransactionType.expense,
        categoryId: 'food',
        accountId: 'cash_default',
        transactionDate: now,
        tags: const ['Food', 'recurring', 'source:chat', 'review:approved'],
        createdAt: now,
      ),
    ]);
    budgets = _Budgets([
      Budget(
        id: 'b1',
        categoryId: 'food',
        limitCents: 40000,
        period: BudgetPeriod.monthly,
        startDate: now,
        createdAt: now,
      ),
    ]);
  });

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1200, 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coinsCurrencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          transactionRepositoryProvider.overrideWithValue(transactions),
          budgetRepositoryProvider.overrideWithValue(budgets),
          expenseAccountOptionsProvider.overrideWith(
            (ref) async => [
              Account(
                id: 'cash_default',
                name: 'Cash',
                type: AccountType.cash,
                balanceCents: 0,
                createdAt: now,
              ),
            ],
          ),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('tapping an expense edits it and keeps app-written tags', (
    tester,
  ) async {
    await pump(tester, const AllExpensesScreen());
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Expense'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('add_expense_amount_field')),
      '12,500',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = transactions.items.single;
    expect(saved.id, 't1');
    expect(saved.amountCents, -1250000);
    expect(saved.tags, ['Food', 'recurring', 'source:chat', 'review:approved']);
    expect(find.text('Expense updated'), findsOneWidget);
    expect(find.text('All expenses'), findsOneWidget);
  });

  testWidgets('deletes an expense and can undo it', (tester) async {
    await pump(tester, const AllExpensesScreen());
    await tester.tap(find.text('Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete expense'));
    await tester.pumpAndSettle();

    expect(find.text('No expenses yet'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('Dinner'), findsOneWidget);
  });

  testWidgets('edits a budget limit in place', (tester) async {
    await pump(tester, const BudgetManagementScreen());
    await tester.tap(find.byTooltip('Budget options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('add_budget_limit_field')),
      '1,500',
    );
    await tester.tap(find.byKey(const ValueKey('add_budget_save_button')));
    await tester.pumpAndSettle();

    expect(budgets.items.single.id, 'b1');
    expect(budgets.items.single.limitCents, 150000);
    expect(find.text(r'$1,500.00 limit'), findsOneWidget);
  });

  testWidgets('names a budget, shows the name, and can clear it', (
    tester,
  ) async {
    await pump(tester, const BudgetManagementScreen());

    Future<void> rename(String name) async {
      await tester.tap(find.byTooltip('Budget options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('add_budget_name_field')),
        name,
      );
      await tester.tap(find.byKey(const ValueKey('add_budget_save_button')));
      await tester.pumpAndSettle();
    }

    await rename('Eating out');
    expect(find.text('Eating out'), findsOneWidget);
    expect(budgets.items.single.limitCents, 40000);

    await rename('');
    expect(budgets.items.single.name, isNull);
    expect(find.text('food'), findsOneWidget);
  });

  testWidgets('deletes a budget only after confirming', (tester) async {
    await pump(tester, const BudgetManagementScreen());

    Future<void> openDelete() async {
      await tester.tap(find.byTooltip('Budget options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
    }

    await openDelete();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(budgets.items, hasLength(1));

    await openDelete();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(budgets.items, isEmpty);
    expect(find.text('No budgets yet'), findsOneWidget);
  });
}

class _Transactions extends Fake implements TransactionRepository {
  _Transactions(this.items);

  List<Transaction> items;

  List<Transaction> get _live =>
      items.where((item) => !item.isDeleted).toList();

  void _replace(String id, Transaction Function(Transaction) change) {
    items = [for (final item in items) item.id == id ? change(item) : item];
  }

  @override
  Stream<List<Transaction>> watchAll() => Stream.value(_live);

  @override
  Future<Result<Transaction>> findById(String id) async =>
      (data: items.firstWhere((item) => item.id == id), error: null);

  @override
  Future<Result<Transaction>> update(Transaction transaction) async {
    _replace(transaction.id, (_) => transaction);
    return (data: transaction, error: null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    _replace(id, (item) => item.copyWith(isDeleted: true));
    return (data: null, error: null);
  }

  @override
  Future<Result<Transaction>> restore(String id) async {
    _replace(id, (item) => item.copyWith(isDeleted: false));
    return findById(id);
  }
}

class _Budgets extends Fake implements BudgetRepository {
  _Budgets(this.items);

  List<Budget> items;
  final _changes = StreamController<void>.broadcast();

  @override
  Stream<List<Budget>> watchActive() async* {
    yield items;
    yield* _changes.stream.map((_) => items);
  }

  @override
  Future<Result<Budget?>> findByCategory(String categoryId) async => (
    data: items.where((item) => item.categoryId == categoryId).firstOrNull,
    error: null,
  );

  @override
  Future<Result<Budget>> update(Budget budget) async {
    items = [for (final item in items) item.id == budget.id ? budget : item];
    _changes.add(null);
    return (data: budget, error: null);
  }

  @override
  Future<Result<void>> delete(String id) async {
    items = items.where((item) => item.id != id).toList();
    _changes.add(null);
    return (data: null, error: null);
  }
}
