import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/transaction.dart';
import '../../domain/repositories/budget_repository.dart';
import '../../domain/models/safe_to_spend.dart';
import '../../domain/models/budget_status.dart';
import '../../domain/services/budget_engine.dart';
import '../../data/repositories/budget_repository_impl.dart';
import '../../data/mappers/budget_mapper.dart';
import 'expense_providers.dart';

/// Budget repository provider
///
/// Uses local datasource for offline-first storage.
/// On web, uses an empty repository so the UI can show a planned state instead
/// of leaking SQLite implementation details.
///
/// Phase: 1 (Foundation)
final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  if (kIsWeb) {
    return WebEmptyBudgetRepository();
  }
  final datasource = ref.watch(coinsLocalDatasourceProvider);
  return BudgetRepositoryImpl(datasource, BudgetMapper());
});

class WebEmptyBudgetRepository implements BudgetRepository {
  const WebEmptyBudgetRepository();

  @override
  Future<Result<Budget>> findById(String id) async {
    return (data: null, error: 'Budgets are not saved on web yet.');
  }

  @override
  Future<Result<Budget?>> findByCategory(String categoryId) async {
    return (data: null, error: null);
  }

  @override
  Future<Result<List<Budget>>> findActive() async {
    return (data: const <Budget>[], error: null);
  }

  @override
  Future<Result<List<Budget>>> findAll() async {
    return (data: const <Budget>[], error: null);
  }

  @override
  Future<Result<Budget>> create(Budget budget) async {
    return (data: null, error: 'Budget creation is coming to web.');
  }

  @override
  Future<Result<Budget>> update(Budget budget) async {
    return (data: null, error: 'Budget editing is coming to web.');
  }

  @override
  Future<Result<void>> deactivate(String id) async {
    return (data: null, error: 'Budget editing is coming to web.');
  }

  @override
  Future<Result<void>> delete(String id) async {
    return (data: null, error: 'Budget editing is coming to web.');
  }

  @override
  Stream<List<Budget>> watchActive() {
    return Stream.value(const <Budget>[]);
  }

  @override
  Stream<Budget?> watchById(String id) {
    return Stream.value(null);
  }

  @override
  Future<Result<bool>> hasBudget(String categoryId) async {
    return (data: false, error: null);
  }
}

/// Watch all active budgets
final activeBudgetsProvider = StreamProvider<List<Budget>>((ref) {
  final repo = ref.watch(budgetRepositoryProvider);
  return repo.watchActive();
});

final budgetEngineProvider = Provider<BudgetEngine>(
  (ref) => BudgetEngineImpl(),
);

/// Safe to spend calculation
///
/// Core feature: calculates how much user can spend today. Watches the budget
/// and expense streams, so it follows every change to either.
final safeToSpendProvider = FutureProvider<SafeToSpend>((ref) async {
  final engine = ref.watch(budgetEngineProvider);
  final budgets = await ref.watch(activeBudgetsProvider.future);
  return engine.calculateSafeToSpend(
    budgets: budgets,
    transactions: await _budgetTransactions(ref, budgets),
    currentDate: DateTime.now(),
  );
});

/// Budget status for all active budgets
final allBudgetStatusProvider = FutureProvider<List<BudgetStatus>>((ref) async {
  final engine = ref.watch(budgetEngineProvider);
  final budgets = await ref.watch(activeBudgetsProvider.future);
  final transactions = await _budgetTransactions(ref, budgets);
  final now = DateTime.now();
  return [
    for (final budget in budgets)
      engine.getBudgetStatus(
        budget: budget,
        transactions: transactions,
        currentDate: now,
      ),
  ];
});

/// Web has no expense store, so expenses are only read once a budget needs
/// them.
Future<List<Transaction>> _budgetTransactions(
  Ref ref,
  List<Budget> budgets,
) async {
  if (budgets.isEmpty) return const [];
  return ref.watch(allExpensesProvider.future);
}

/// Set/update budget state notifier
final setBudgetProvider =
    StateNotifierProvider.autoDispose<SetBudgetNotifier, AsyncValue<void>>(
      (ref) => SetBudgetNotifier(ref),
    );

class SetBudgetNotifier extends StateNotifier<AsyncValue<void>> {
  final Ref _ref;

  SetBudgetNotifier(this._ref) : super(const AsyncValue.data(null));

  Future<void> setBudget(Budget budget) async {
    state = const AsyncValue.loading();
    try {
      final repo = _ref.read(budgetRepositoryProvider);
      final existing = await repo.findByCategory(budget.categoryId);
      final existingBudget = existing.data;

      // A category has one budget: saving it again changes the stored row,
      // which is found by its own id, not by the new one.
      final result = existingBudget != null
          ? await repo.update(
              budget.copyWith(
                id: existingBudget.id,
                // Adding a second budget without a name keeps the first name;
                // clearing the name in an edit removes it.
                name: budget.id == existingBudget.id
                    ? budget.name
                    : budget.name ?? existingBudget.name,
              ),
            )
          : await repo.create(budget);
      if (result.error != null) {
        state = AsyncValue.error(result.error!, StackTrace.current);
        return;
      }
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> deactivateBudget(String budgetId) async {
    state = const AsyncValue.loading();
    try {
      final repo = _ref.read(budgetRepositoryProvider);
      await repo.deactivate(budgetId);
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}
