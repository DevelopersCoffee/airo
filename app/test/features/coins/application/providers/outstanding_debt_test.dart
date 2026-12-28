import 'package:airo_app/core/database/app_database_native.dart';
import 'package:airo_app/features/coins/application/providers/group_providers.dart';
import 'package:airo_app/features/coins/application/providers/settlement_providers.dart';
import 'package:airo_app/features/coins/data/datasources/coins_local_datasource_impl.dart';
import 'package:drift/native.dart';
import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dashboard count follows the debts the group screen lists', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final datasource = CoinsLocalDatasourceImpl(db);
    final groups = GroupRepositoryImpl(datasource, GroupMapper());
    final settlements = SettlementRepositoryImpl(
      datasource,
      SettlementMapper(),
    );
    final container = ProviderContainer(
      overrides: [
        groupRepositoryProvider.overrideWithValue(groups),
        settlementRepositoryProvider.overrideWithValue(settlements),
      ],
    )..listen(outstandingDebtCountProvider, (_, _) {});
    addTearDown(() async {
      container.dispose();
      await db.close();
    });
    final now = DateTime(2026, 12, 28);

    Future<int> count() async {
      await pumpEventQueue();
      return container.read(outstandingDebtCountProvider.future);
    }

    await groups.create(
      Group(id: 'g1', name: 'Trip', creatorId: 'local_user', createdAt: now),
    );
    expect(await count(), 0);

    final added = await groups.addExpense(
      SharedExpense(
        id: 'e1',
        groupId: 'g1',
        description: 'Dinner',
        totalAmountCents: 10100,
        categoryId: 'food',
        paidByUserId: 'local_user',
        splits: [
          SplitEntry(
            id: 's1',
            sharedExpenseId: 'e1',
            userId: 'local_user',
            amountCents: 5050,
            createdAt: now,
          ),
          SplitEntry(
            id: 's2',
            sharedExpenseId: 'e1',
            userId: 'rahul',
            amountCents: 5050,
            createdAt: now,
          ),
        ],
        expenseDate: now,
        createdAt: now,
      ),
    );
    expect(added.error, isNull);
    expect(await count(), 1);

    await settlements.create(
      Settlement(
        id: 'p1',
        groupId: 'g1',
        fromUserId: 'rahul',
        toUserId: 'local_user',
        amountCents: 5050,
        status: SettlementStatus.completed,
        settlementDate: now,
        createdAt: now,
      ),
    );
    expect(await count(), 0);
  });
}
