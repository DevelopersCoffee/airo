import 'package:feature_coins_core/feature_coins_core.dart';
import 'package:test/test.dart';

void main() {
  Budget budget(String? name) => Budget(
    id: 'b',
    name: name,
    categoryId: 'food',
    limitCents: 50000,
    period: BudgetPeriod.monthly,
    startDate: DateTime(2026, 5),
    createdAt: DateTime(2026, 5),
  );

  test('a budget title says "budget" once', () {
    expect(budget(null).titleWithBudget, 'food budget');
    expect(budget('Food').titleWithBudget, 'Food budget');
    expect(budget('Food budget').titleWithBudget, 'Food budget');
    expect(budget('Trip Budget ').titleWithBudget, 'Trip Budget');
  });
}
