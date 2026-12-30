import 'package:core_app_shell/core_app_shell.dart';
import 'package:airo_app/features/coins/application/providers/expense_providers.dart';
import 'package:airo_app/features/coins/application/providers/coins_currency_provider.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:airo_app/features/coins/presentation/screens/add_expense_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../coins_currency_test_overrides.dart';

void main() {
  late SharedPreferences coinsTestPrefs;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    coinsTestPrefs = await SharedPreferences.getInstance();
  });

  testWidgets('saves an expense after choosing category and account', (
    tester,
  ) async {
    final repository = _CapturingTransactionRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coinsCurrencyProviderTestOverride(coinsTestPrefs),
          coinsCurrencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
          transactionRepositoryProvider.overrideWithValue(repository),
          expenseAccountOptionsProvider.overrideWith(
            (ref) async => [
              Account(
                id: 'cash',
                name: 'Cash',
                type: AccountType.cash,
                balanceCents: 10000,
                currencyCode: 'USD',
                createdAt: DateTime(2026, 5, 13),
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: AddExpenseScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.enterText(find.byType(TextFormField).at(0), '12.50');
    await tester.enterText(find.byType(TextFormField).at(1), 'Lunch');
    await tester.tap(find.text('Food'));
    await tester.pump();
    await tester.tap(find.text('Cash'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();

    expect(repository.createdTransaction?.description, 'Lunch');
    expect(repository.createdTransaction?.amountCents, -1250);
    expect(repository.createdTransaction?.categoryId, 'food');
    expect(repository.createdTransaction?.accountId, 'cash');
  });

  testWidgets('surfaces finance-focused entry aids and inline errors', (
    tester,
  ) async {
    // Short enough that the account choice starts off screen.
    tester.view.physicalSize = const Size(400, 420);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coinsCurrencyProviderTestOverride(coinsTestPrefs),
          coinsCurrencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('INR'),
          ),
          expenseAccountOptionsProvider.overrideWith(
            (ref) async => [
              Account(
                id: 'cash',
                name: 'Cash',
                type: AccountType.cash,
                balanceCents: 10000,
                currencyCode: 'INR',
                createdAt: DateTime(2026, 5, 13),
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: AddExpenseScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Budget tag'), findsOneWidget);
    expect(find.text('Recurring expense'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), '850');
    await tester.enterText(find.byType(TextFormField).at(1), 'Dinner');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('Choose a category'), findsOneWidget);
    expect(find.text('Choose who paid'), findsOneWidget);

    await tester.ensureVisible(find.text('Food'));
    await tester.tap(find.text('Food'));
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 2000),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose who paid').hitTestable(), findsNothing);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Choose who paid').hitTestable(), findsOneWidget);
  });

  group('Back', () {
    Future<void> openForm(WidgetTester tester, {Transaction? expense}) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coinsCurrencyProviderTestOverride(coinsTestPrefs),
            transactionRepositoryProvider.overrideWithValue(
              _CapturingTransactionRepository(),
            ),
            expenseAccountOptionsProvider.overrideWith(
              (ref) async => [
                Account(
                  id: 'cash',
                  name: 'Cash',
                  type: AccountType.cash,
                  balanceCents: 10000,
                  currencyCode: 'INR',
                  createdAt: DateTime(2026, 5, 13),
                ),
              ],
            ),
          ],
          child: const MaterialApp(home: Scaffold(body: Text('Dashboard'))),
        ),
      );
      Navigator.of(tester.element(find.text('Dashboard'))).push(
        MaterialPageRoute<void>(
          builder: (_) => AddExpenseScreen(expense: expense),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> back(WidgetTester tester) async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    testWidgets('leaves an untouched form without asking', (tester) async {
      await openForm(tester);
      await back(tester);
      expect(find.text('Dashboard'), findsOneWidget);
    });

    testWidgets('asks before losing what was typed', (tester) async {
      await openForm(tester);
      await tester.enterText(find.byType(TextFormField).at(1), 'Lunch');
      await tester.pump();

      await back(tester);
      expect(find.text('Discard this expense?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Lunch'), findsOneWidget);

      // The arrow in the title bar asks too.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Dashboard'), findsOneWidget);
    });

    testWidgets('asks after a choice, but not once it is undone by typing', (
      tester,
    ) async {
      await openForm(tester);
      await tester.enterText(find.byType(TextFormField).at(0), '12');
      await tester.pump();
      await tester.enterText(find.byType(TextFormField).at(0), '');
      await tester.pump();
      await back(tester);
      expect(find.text('Dashboard'), findsOneWidget);

      await openForm(tester);
      await tester.ensureVisible(find.text('Food'));
      await tester.tap(find.text('Food'));
      await tester.pump();
      await back(tester);
      expect(find.text('Discard this expense?'), findsOneWidget);
    });

    testWidgets('editing an expense asks only after a change', (tester) async {
      final expense = Transaction(
        id: 't1',
        description: 'Lunch',
        amountCents: -1250,
        type: TransactionType.expense,
        categoryId: 'food',
        accountId: 'cash',
        transactionDate: DateTime(2026, 5, 13),
        createdAt: DateTime(2026, 5, 13),
      );
      await openForm(tester, expense: expense);
      await back(tester);
      expect(find.text('Dashboard'), findsOneWidget);

      await openForm(tester, expense: expense);
      await tester.enterText(find.byType(TextFormField).at(1), 'Dinner');
      await tester.pump();
      await back(tester);
      expect(find.text('Discard your changes?'), findsOneWidget);
    });

    testWidgets('saving closes the form without asking', (tester) async {
      await openForm(tester);
      await tester.enterText(find.byType(TextFormField).at(0), '12.50');
      await tester.enterText(find.byType(TextFormField).at(1), 'Lunch');
      await tester.ensureVisible(find.text('Food'));
      await tester.tap(find.text('Food'));
      await tester.ensureVisible(find.text('Cash'));
      await tester.tap(find.text('Cash'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('What you entered has not been saved.'), findsNothing);
      expect(find.text('Dashboard'), findsOneWidget);
    });
  });

  testWidgets('prefills an expense from a quick-add draft', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          coinsCurrencyProviderTestOverride(coinsTestPrefs),
          coinsCurrencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('INR'),
          ),
        ],
        child: const MaterialApp(
          home: AddExpenseScreen(
            initialDraft: QuickExpenseDraft(
              description: 'Netflix',
              amountCents: 64900,
              categoryId: 'shopping',
              budgetTag: 'Entertainment',
              isRecurring: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.widgetWithText(TextFormField, 'Netflix'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '649.00'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Entertainment'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
  });
}

class _CapturingTransactionRepository implements TransactionRepository {
  Transaction? createdTransaction;

  @override
  Future<Result<Transaction>> create(Transaction transaction) async {
    createdTransaction = transaction;
    return (data: transaction, error: null);
  }

  @override
  Future<Result<void>> delete(String id) async => (data: null, error: null);

  @override
  Future<Result<List<Transaction>>> findByAccount(String accountId) async =>
      (data: <Transaction>[], error: null);

  @override
  Future<Result<List<Transaction>>> findByCategory(String categoryId) async =>
      (data: <Transaction>[], error: null);

  @override
  Future<Result<List<Transaction>>> findByDateRange(
    DateTime start,
    DateTime end,
  ) async => (data: <Transaction>[], error: null);

  @override
  Future<Result<Transaction>> findById(String id) async =>
      (data: null, error: 'not found');

  @override
  Future<Result<List<Transaction>>> findRecent({int limit = 10}) async =>
      (data: <Transaction>[], error: null);

  @override
  Future<Result<List<Transaction>>> findByTag(String tag) async =>
      (data: <Transaction>[], error: null);

  @override
  Future<Result<Map<String, int>>> getSpentByCategory(
    DateTime start,
    DateTime end,
  ) async => (data: <String, int>{}, error: null);

  @override
  Future<Result<int>> getTotalSpent(DateTime start, DateTime end) async =>
      (data: 0, error: null);

  @override
  Future<Result<void>> hardDelete(String id) async => (data: null, error: null);

  @override
  Future<Result<Transaction>> restore(String id) async =>
      (data: null, error: 'not found');

  @override
  Future<Result<List<Transaction>>> search(String query) async =>
      (data: <Transaction>[], error: null);

  @override
  Future<Result<Transaction>> update(Transaction transaction) async =>
      (data: transaction, error: null);

  @override
  Stream<List<Transaction>> watchAll() => Stream.value(<Transaction>[]);

  @override
  Stream<List<Transaction>> watchByCategory(String categoryId) =>
      Stream.value(<Transaction>[]);

  @override
  Stream<List<Transaction>> watchByDate(DateTime date) =>
      Stream.value(<Transaction>[]);
}
