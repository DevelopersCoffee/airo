import 'package:airo_app/core/database/app_database_native.dart';
import 'package:airo_app/features/coins/application/providers/budget_providers.dart';
import 'package:airo_app/features/coins/application/providers/coins_currency_provider.dart';
import 'package:airo_app/features/coins/application/providers/expense_providers.dart';
import 'package:airo_app/features/coins/data/datasources/coins_local_datasource_impl.dart';
import 'package:airo_app/features/coins/presentation/screens/budget_management_screen.dart';
import 'package:core_app_shell/core_app_shell.dart';
import 'package:drift/native.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late CoinsLocalDatasourceImpl datasource;
  late ProviderContainer container;
  final now = DateTime.now();

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    datasource = CoinsLocalDatasourceImpl(db);
    container = ProviderContainer(
      overrides: [
        budgetRepositoryProvider.overrideWithValue(
          BudgetRepositoryImpl(datasource, BudgetMapper()),
        ),
        transactionRepositoryProvider.overrideWithValue(
          TransactionRepositoryImpl(datasource, TransactionMapper()),
        ),
      ],
    );
    // Riverpod pauses streams nobody listens to; on screen the dashboard does.
    container
      ..listen(allBudgetStatusProvider, (_, _) {})
      ..listen(safeToSpendProvider, (_, _) {})
      ..listen(setBudgetProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Budget budget(
    int limitCents, {
    String id = 'b1',
    String category = 'food',
    DateTime? start,
  }) => Budget(
    id: id,
    categoryId: category,
    limitCents: limitCents,
    period: BudgetPeriod.monthly,
    startDate: start ?? now,
    createdAt: now,
  );

  Future<void> save(Budget budget) async {
    await container.read(setBudgetProvider.notifier).setBudget(budget);
    await pumpEventQueue();
  }

  Future<void> spend(String id, String category, int cents) async {
    final result = await container
        .read(transactionRepositoryProvider)
        .create(
          Transaction(
            id: id,
            description: id,
            amountCents: -cents,
            type: TransactionType.expense,
            categoryId: category,
            accountId: 'cash',
            transactionDate: now,
            createdAt: now,
          ),
        );
    expect(result.error, isNull);
    await pumpEventQueue();
  }

  /// Read without invalidating anything: the figures follow the database.
  Future<List<BudgetStatus>> statuses() async {
    await pumpEventQueue();
    return container.read(allBudgetStatusProvider.future);
  }

  test('budget status uses what was really spent in the category', () async {
    await save(budget(40000));
    await spend('groceries', 'food', 42000);
    await spend('rent', 'bills', 1250000);

    final status = (await statuses()).single;

    expect(status.spentCents, 42000);
    expect(status.percentUsed, 105);
    expect(status.isOverBudget, isTrue);

    final safe = await container.read(safeToSpendProvider.future);
    expect(safe.hasBudget, isTrue);
    expect(safe.remainingCents, -2000);
  });

  test('safe to spend is above zero with an unspent budget', () async {
    await save(budget(3100000));

    final safe = await container.read(safeToSpendProvider.future);

    expect(safe.amountCents, greaterThan(0));
  });

  test('an overspent budget is not reported as maintained', () async {
    await save(budget(40000));
    await spend('groceries', 'food', 42000);

    final insights = const FinanceInsightService().generate(
      recentTransactions: await container.read(recentExpensesProvider.future),
      budgetStatuses: await statuses(),
    );

    expect(insights.single.severity, FinanceInsightSeverity.danger);
  });

  test('saving a category again changes its one budget', () async {
    await save(budget(40000));
    await save(budget(50000, id: 'b2'));

    final saved = (await statuses()).single.budget;

    expect(saved.id, 'b1');
    expect(saved.limitCents, 50000);
  });

  test('a monthly budget carries over until a newer one replaces it', () async {
    final lastMonth = DateTime(now.year, now.month - 1);
    await datasource.insertBudget(
      BudgetMapper().toEntity(budget(40000, start: lastMonth)),
    );
    expect((await statuses()).single.budget.limitCents, 40000);

    await datasource.insertBudget(
      BudgetMapper().toEntity(budget(60000, id: 'b2')),
    );
    expect((await statuses()).single.budget.limitCents, 60000);
    expect((await datasource.getBudgetByCategory('food'))?.id, 'b2');
  });

  test('deleting a budget does not bring back an older month', () async {
    final lastMonth = DateTime(now.year, now.month - 1);
    await datasource.insertBudget(
      BudgetMapper().toEntity(budget(40000, start: lastMonth)),
    );
    await datasource.insertBudget(
      BudgetMapper().toEntity(budget(60000, id: 'b2')),
    );

    await container.read(budgetRepositoryProvider).delete('b2');

    expect(await statuses(), isEmpty);
  });

  test('deleted expenses leave every total', () async {
    await save(budget(40000));
    await spend('groceries', 'food', 42000);
    await container.read(transactionRepositoryProvider).delete('groceries');

    expect((await statuses()).single.spentCents, 0);
    expect(await container.read(spentTodayProvider.future), 0);
    expect(await container.read(spentThisMonthProvider.future), 0);
    expect(await container.read(recentExpensesProvider.future), isEmpty);
  });

  testWidgets('budget card shows the real amount and percentage', (
    tester,
  ) async {
    final status = BudgetStatus.calculate(
      budget: budget(40000),
      spentCents: 42000,
      transactionCount: 1,
      periodStart: now,
      periodEnd: now,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          allBudgetStatusProvider.overrideWith((ref) async => [status]),
          coinsCurrencyFormatterProvider.overrideWithValue(
            CurrencyFormatter.fromCode('USD'),
          ),
        ],
        child: const MaterialApp(home: BudgetManagementScreen()),
      ),
    );
    await tester.pump();

    expect(find.textContaining(r'$420.00 spent (105%)'), findsOneWidget);
    expect(find.textContaining(r'$20.00 over budget'), findsOneWidget);
  });
}
