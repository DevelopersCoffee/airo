import 'package:core_data/core_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/parental_pin_coordinator.dart';
import 'iptv_providers.dart' show sharedPreferencesProvider;

export '../services/parental_pin_coordinator.dart';

final secureStoreProvider = Provider<SecureStore>((ref) {
  return SecureStoreFactory.createSecure();
});

final parentalPinCoordinatorInstanceProvider =
    Provider<ParentalPinCoordinator>((ref) {
  final secureStore = ref.watch(secureStoreProvider);
  final prefs = ref.watch(sharedPreferencesProvider);
  return ParentalPinCoordinator(
    secureStore: secureStore,
    prefs: prefs,
  );
});

class ParentalPinNotifier extends Notifier<ParentalPinState> {
  late final ParentalPinCoordinator _coordinator;

  @override
  ParentalPinState build() {
    _coordinator = ref.watch(parentalPinCoordinatorInstanceProvider);
    Future.microtask(_init);
    return _coordinator.state;
  }

  Future<void> _init() async {
    final initialized = await _coordinator.initialize();
    if (ref.mounted) {
      state = initialized;
    }
  }

  Future<void> setPin(String pin) async {
    await _coordinator.setPin(pin);
    state = _coordinator.state;
  }

  Future<bool> verifyPin(String pin) async {
    final result = await _coordinator.verifyPin(pin);
    state = _coordinator.state;
    return result;
  }

  Future<bool> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    final result = await _coordinator.changePin(oldPin: oldPin, newPin: newPin);
    state = _coordinator.state;
    return result;
  }

  Future<void> clearPin() async {
    await _coordinator.clearPin();
    state = _coordinator.state;
  }

  Future<void> setSettingsLockEnabled(bool enabled) async {
    await _coordinator.setSettingsLockEnabled(enabled);
    state = _coordinator.state;
  }

  Future<void> toggleChannelLock(String channelId) async {
    await _coordinator.toggleChannelLock(channelId);
    state = _coordinator.state;
  }

  Future<void> unlockAllChannels() async {
    await _coordinator.unlockAllChannels();
    state = _coordinator.state;
  }

  Future<void> toggleGroupLock(String groupName) async {
    await _coordinator.toggleGroupLock(groupName);
    state = _coordinator.state;
  }

  void lockSession() {
    _coordinator.lockSession();
    state = _coordinator.state;
  }

  bool isChannelLocked(String channelId, [String? groupName]) =>
      _coordinator.isChannelLocked(channelId, groupName);

  bool isSettingsRestricted() => _coordinator.isSettingsRestricted();
}

final parentalPinCoordinatorProvider =
    NotifierProvider<ParentalPinNotifier, ParentalPinState>(
  ParentalPinNotifier.new,
);

final isChannelLockedProvider =
    Provider.family<bool, ({String channelId, String? groupName})>((ref, arg) {
  final notifier = ref.watch(parentalPinCoordinatorProvider.notifier);
  ref.watch(parentalPinCoordinatorProvider);
  return notifier.isChannelLocked(arg.channelId, arg.groupName);
});

final isSettingsRestrictedProvider = Provider<bool>((ref) {
  final notifier = ref.watch(parentalPinCoordinatorProvider.notifier);
  ref.watch(parentalPinCoordinatorProvider);
  return notifier.isSettingsRestricted();
});
