import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/remote_remap_models.dart';
import '../services/tv_remap_coordinator.dart';
import 'iptv_providers.dart' show sharedPreferencesProvider;

export '../../domain/remote_remap_models.dart';
export '../services/tv_remap_coordinator.dart';

final tvRemapCoordinatorProvider = Provider<TvRemapCoordinator>((ref) {
  return const TvRemapCoordinator();
});

class TvRemapProfileNotifier extends Notifier<TvRemapProfile> {
  @override
  TvRemapProfile build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final coordinator = ref.watch(tvRemapCoordinatorProvider);
    return coordinator.loadProfile(prefs);
  }

  /// Remaps [trigger] to [action] and persists the change (#1620).
  Future<void> remap(TvInputTrigger trigger, TvRemapAction action) async {
    final updated = state.withRemap(trigger, action);
    state = updated;
    final prefs = ref.read(sharedPreferencesProvider);
    final coordinator = ref.read(tvRemapCoordinatorProvider);
    await coordinator.saveProfile(prefs, updated);
  }

  /// Resets the device profile back to initial defaults (#1620).
  Future<void> resetToDefaults() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final coordinator = ref.read(tvRemapCoordinatorProvider);
    await coordinator.resetProfile(prefs, profileId: state.profileId);
    state = TvRemapProfile(profileId: state.profileId);
  }
}

final tvRemapProfileProvider =
    NotifierProvider<TvRemapProfileNotifier, TvRemapProfile>(() {
  return TvRemapProfileNotifier();
});
