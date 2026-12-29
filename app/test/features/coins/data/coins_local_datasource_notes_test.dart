import 'package:airo_app/core/database/app_database_native.dart';
import 'package:airo_app/features/coins/application/providers/budget_providers.dart';
import 'package:airo_app/features/coins/data/datasources/coins_local_datasource_impl.dart';
import 'package:drift/native.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs the real repositories on a real SQLite database, so a field that has
/// no column fails here.
void main() {
  final now = DateTime.now();
  late AppDatabase db;
  late CoinsLocalDatasourceImpl datasource;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    datasource = CoinsLocalDatasourceImpl(db);
  });
  tearDown(() => db.close());

  Transaction expense(String id, {String? notes}) => Transaction(
    id: id,
    description: 'Dinner',
    amountCents: -42000,
    type: TransactionType.expense,
    categoryId: 'food',
    accountId: 'cash',
    transactionDate: now,
    notes: notes,
    createdAt: now,
  );

  Budget budget(String id, {String? name, int limitCents = 40000}) => Budget(
    id: id,
    name: name,
    categoryId: 'food',
    limitCents: limitCents,
    period: BudgetPeriod.monthly,
    startDate: now,
    createdAt: now,
  );

  test('expense notes are saved, changed and searchable', () async {
    final repo = TransactionRepositoryImpl(datasource, TransactionMapper());
    await repo.create(expense('t1', notes: 'Split with Alex'));
    expect((await repo.findById('t1')).data!.notes, 'Split with Alex');
    expect(await datasource.searchTransactions('Alex'), hasLength(1));

    await repo.update(expense('t1', notes: 'Paid back'));
    expect((await repo.findById('t1')).data!.notes, 'Paid back');

    await repo.delete('t1');
    expect(await datasource.searchTransactions('Dinner'), isEmpty);
  });

  test('budget names are saved and can be cleared', () async {
    final container = ProviderContainer(
      overrides: [
        budgetRepositoryProvider.overrideWithValue(
          BudgetRepositoryImpl(datasource, BudgetMapper()),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.listen(setBudgetProvider, (_, _) {});
    final notifier = container.read(setBudgetProvider.notifier);
    Future<Budget> stored() async =>
        (await container.read(budgetRepositoryProvider).findActive())
            .data!
            .single;

    await notifier.setBudget(budget('b1', name: 'Eating out'));
    expect((await stored()).displayName, 'Eating out');

    // Adding the category again without a name keeps the first one.
    await notifier.setBudget(budget('b2', limitCents: 50000));
    expect((await stored()).displayName, 'Eating out');
    expect((await stored()).limitCents, 50000);

    await notifier.setBudget(budget('b1'));
    expect((await stored()).displayName, 'food');
  });

  test('an archived group comes back when it is saved again', () async {
    final repo = GroupRepositoryImpl(datasource, GroupMapper());
    final group = Group(id: 'g1', name: 'Goa', creatorId: 'me', createdAt: now);
    await repo.create(group);
    await repo.archive('g1');
    expect((await repo.findActive()).data, isEmpty);

    await repo.update(group);
    expect((await repo.findActive()).data, hasLength(1));
  });
}
