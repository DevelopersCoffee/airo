import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../domain/entities/settlement.dart';
import '../../domain/repositories/settlement_repository.dart';
import '../../domain/services/balance_engine.dart';
import '../../domain/models/balance_summary.dart';
import '../../data/repositories/settlement_repository_impl.dart';
import '../../data/mappers/settlement_mapper.dart';
import 'cloud_mode_provider.dart';
import 'group_providers.dart';
import 'expense_providers.dart';

/// Settlement repository provider
///
/// Uses local datasource for offline-first storage.
/// On web, throws UnimplementedError (no SQLite support).
///
/// Phase: 2 (Split Engine)
final settlementRepositoryProvider = Provider<SettlementRepository>((ref) {
  if (kIsWeb) {
    throw UnimplementedError('Coins feature not supported on web (no SQLite)');
  }
  final datasource = ref.watch(coinsLocalDatasourceProvider);
  return SettlementRepositoryImpl(datasource, SettlementMapper());
});

/// Balance engine provider
final balanceEngineProvider = Provider<BalanceEngine>((ref) {
  return BalanceEngineImpl();
});

/// Watch settlements for a group
final groupSettlementsProvider =
    StreamProvider.family<List<Settlement>, String>((ref, groupId) {
      final repo = ref.watch(settlementRepositoryProvider);
      return repo.watchByGroup(groupId);
    });

/// Balance summary for a group, recalculated whenever its expenses or
/// settlements change.
final groupBalanceSummaryProvider =
    FutureProvider.family<BalanceSummary, String>((ref, groupId) async {
      final engine = ref.watch(balanceEngineProvider);
      final (expenses, settlements) = await (
        ref.watch(groupExpensesProvider(groupId).future),
        ref.watch(groupSettlementsProvider(groupId).future),
      ).wait;

      return engine.calculateBalanceSummary(
        groupId: groupId,
        expenses: expenses,
        settlements: settlements,
      );
    });

/// What this device's user is owed (positive) or owes (negative) in a group.
/// Local groups know them as `local_user`, cloud groups by their identity.
final myGroupBalanceProvider = FutureProvider.family<int, String>((
  ref,
  groupId,
) async {
  final userId = ref.watch(coinsCloudModeControllerProvider).value?.user?.id;
  final summary = await ref.watch(groupBalanceSummaryProvider(groupId).future);
  return {
    'local_user',
    ?userId,
  }.fold<int>(0, (sum, id) => sum + (summary.netBalances[id] ?? 0));
});

/// How many payments would settle every active group: the "X owes Y" rows the
/// group screens list. Recorded settlements are already taken off the balances.
final outstandingDebtCountProvider = FutureProvider<int>((ref) async {
  final groups = await ref.watch(activeGroupsProvider.future);
  final summaries = await Future.wait([
    for (final group in groups)
      ref.watch(groupBalanceSummaryProvider(group.id).future),
  ]);
  return summaries.fold<int>(
    0,
    (count, summary) => count + summary.simplifiedDebts.length,
  );
});

/// Record settlement state notifier
final recordSettlementProvider =
    StateNotifierProvider.autoDispose<
      RecordSettlementNotifier,
      AsyncValue<Settlement?>
    >((ref) => RecordSettlementNotifier(ref));

class RecordSettlementNotifier extends StateNotifier<AsyncValue<Settlement?>> {
  final Ref _ref;

  RecordSettlementNotifier(this._ref) : super(const AsyncValue.data(null));

  Future<void> recordSettlement(Settlement settlement) async {
    state = const AsyncValue.loading();
    try {
      final repo = _ref.read(settlementRepositoryProvider);
      final result = await repo.create(settlement);
      if (result.error != null) {
        state = AsyncValue.error(result.error!, StackTrace.current);
      } else {
        state = AsyncValue.data(result.data);
      }
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> completeSettlement(String settlementId) async {
    state = const AsyncValue.loading();
    try {
      final repo = _ref.read(settlementRepositoryProvider);
      final result = await repo.complete(settlementId);
      if (result.error != null) {
        state = AsyncValue.error(result.error!, StackTrace.current);
      } else {
        state = AsyncValue.data(result.data);
      }
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> cancelSettlement(String settlementId) async {
    state = const AsyncValue.loading();
    try {
      final repo = _ref.read(settlementRepositoryProvider);
      await repo.cancel(settlementId);
      state = const AsyncValue.data(null);
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }
}
