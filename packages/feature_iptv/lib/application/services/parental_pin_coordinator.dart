import 'dart:convert';
import 'dart:math';

import 'package:core_data/core_data.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Immutable state describing parental PIN and locked content status.
class ParentalPinState {
  const ParentalPinState({
    required this.isPinSet,
    required this.isSettingsLocked,
    required this.lockedChannelIds,
    required this.lockedGroupNames,
    required this.isSessionUnlocked,
    this.lockoutUntil,
    this.failedAttempts = 0,
  });

  final bool isPinSet;
  final bool isSettingsLocked;
  final Set<String> lockedChannelIds;
  final Set<String> lockedGroupNames;
  final bool isSessionUnlocked;
  final DateTime? lockoutUntil;
  final int failedAttempts;

  bool get isLockedOut =>
      lockoutUntil != null && DateTime.now().isBefore(lockoutUntil!);

  ParentalPinState copyWith({
    bool? isPinSet,
    bool? isSettingsLocked,
    Set<String>? lockedChannelIds,
    Set<String>? lockedGroupNames,
    bool? isSessionUnlocked,
    DateTime? lockoutUntil,
    int? failedAttempts,
  }) {
    return ParentalPinState(
      isPinSet: isPinSet ?? this.isPinSet,
      isSettingsLocked: isSettingsLocked ?? this.isSettingsLocked,
      lockedChannelIds: lockedChannelIds ?? this.lockedChannelIds,
      lockedGroupNames: lockedGroupNames ?? this.lockedGroupNames,
      isSessionUnlocked: isSessionUnlocked ?? this.isSessionUnlocked,
      lockoutUntil: lockoutUntil ?? this.lockoutUntil,
      failedAttempts: failedAttempts ?? this.failedAttempts,
    );
  }
}

/// Service managing parental PIN configuration, cryptographic verification,
/// per-channel locking, and settings protection.
///
/// Acceptance criteria (#1625):
/// - PIN never stored in plaintext (salted SHA-256 in [SecureStore]).
/// - Per-channel lock toggle in channel list UI.
/// - Settings lock survives app restart (persisted in [SharedPreferences]).
/// - 5 failed attempts triggers a 30-second lockout to mitigate brute force.
class ParentalPinCoordinator {
  ParentalPinCoordinator({
    required this.secureStore,
    required this.prefs,
  });

  final SecureStore secureStore;
  final SharedPreferences prefs;

  static const String _hashKey = 'parental_pin.hash';
  static const String _saltKey = 'parental_pin.salt';
  static const String _settingsLockedKey = 'parental_pin.settings_locked';
  static const String _lockedChannelsKey = 'parental_pin.locked_channels';
  static const String _lockedGroupsKey = 'parental_pin.locked_groups';

  ParentalPinState _state = const ParentalPinState(
    isPinSet: false,
    isSettingsLocked: false,
    lockedChannelIds: {},
    lockedGroupNames: {},
    isSessionUnlocked: false,
  );

  ParentalPinState get state => _state;

  /// Loads persisted settings and checks whether a PIN is configured.
  Future<ParentalPinState> initialize() async {
    final hasHash = await secureStore.containsKey(key: _hashKey);
    final isSettingsLocked = prefs.getBool(_settingsLockedKey) ?? false;
    final lockedChannels =
        prefs.getStringList(_lockedChannelsKey)?.toSet() ?? <String>{};
    final lockedGroups =
        prefs.getStringList(_lockedGroupsKey)?.toSet() ?? <String>{};

    _state = ParentalPinState(
      isPinSet: hasHash,
      isSettingsLocked: isSettingsLocked,
      lockedChannelIds: lockedChannels,
      lockedGroupNames: lockedGroups,
      isSessionUnlocked: false,
    );
    return _state;
  }

  /// Sets or replaces the parental PIN.
  /// Never stores plaintext — computes a salted SHA-256 digest.
  Future<void> setPin(String pin) async {
    final salt = _generateSalt();
    final hash = _hashPin(pin, salt);

    await secureStore.write(key: _saltKey, value: salt);
    await secureStore.write(key: _hashKey, value: hash);

    _state = _state.copyWith(
      isPinSet: true,
      failedAttempts: 0,
      lockoutUntil: null,
      isSessionUnlocked: true,
    );
  }

  /// Verifies [pin] against the stored salted hash.
  /// Enforces a 30s lockout after 5 consecutive failures.
  Future<bool> verifyPin(String pin) async {
    if (_state.isLockedOut) {
      return false;
    }

    final salt = await secureStore.read(key: _saltKey);
    final storedHash = await secureStore.read(key: _hashKey);

    if (salt == null || storedHash == null) {
      return false;
    }

    final computed = _hashPin(pin, salt);
    if (computed == storedHash) {
      _state = _state.copyWith(
        failedAttempts: 0,
        lockoutUntil: null,
        isSessionUnlocked: true,
      );
      return true;
    }

    final nextAttempts = _state.failedAttempts + 1;
    final lockout = nextAttempts >= 5
        ? DateTime.now().add(const Duration(seconds: 30))
        : null;

    _state = _state.copyWith(
      failedAttempts: nextAttempts,
      lockoutUntil: lockout,
    );
    return false;
  }

  /// Changes PIN after verifying [oldPin].
  Future<bool> changePin({
    required String oldPin,
    required String newPin,
  }) async {
    final verified = await verifyPin(oldPin);
    if (!verified) return false;
    await setPin(newPin);
    return true;
  }

  /// Removes the PIN and unlocks all settings restrictions.
  Future<void> clearPin() async {
    await secureStore.delete(key: _saltKey);
    await secureStore.delete(key: _hashKey);
    await prefs.setBool(_settingsLockedKey, false);

    _state = _state.copyWith(
      isPinSet: false,
      isSettingsLocked: false,
      isSessionUnlocked: false,
      failedAttempts: 0,
      lockoutUntil: null,
    );
  }

  /// Locks or unlocks settings/source management access across app restarts.
  Future<void> setSettingsLockEnabled(bool enabled) async {
    await prefs.setBool(_settingsLockedKey, enabled);
    _state = _state.copyWith(isSettingsLocked: enabled);
  }

  /// Toggles per-channel lock for [channelId].
  Future<void> toggleChannelLock(String channelId) async {
    final updated = Set<String>.from(_state.lockedChannelIds);
    if (updated.contains(channelId)) {
      updated.remove(channelId);
    } else {
      updated.add(channelId);
    }
    await prefs.setStringList(_lockedChannelsKey, updated.toList());
    _state = _state.copyWith(lockedChannelIds: updated);
  }

  /// Unlocks all currently locked channels.
  Future<void> unlockAllChannels() async {
    await prefs.setStringList(_lockedChannelsKey, const []);
    _state = _state.copyWith(lockedChannelIds: const {});
  }

  /// Toggles group/category lock for [groupName].
  Future<void> toggleGroupLock(String groupName) async {
    final updated = Set<String>.from(_state.lockedGroupNames);
    if (updated.contains(groupName)) {
      updated.remove(groupName);
    } else {
      updated.add(groupName);
    }
    await prefs.setStringList(_lockedGroupsKey, updated.toList());
    _state = _state.copyWith(lockedGroupNames: updated);
  }

  /// Locks the active session again (e.g. on background or explicit relock).
  void lockSession() {
    _state = _state.copyWith(isSessionUnlocked: false);
  }

  /// Checks whether tuning to [channelId] is currently restricted.
  bool isChannelLocked(String channelId, [String? groupName]) {
    if (!_state.isPinSet || _state.isSessionUnlocked) {
      return false;
    }
    if (_state.lockedChannelIds.contains(channelId)) {
      return true;
    }
    if (groupName != null && _state.lockedGroupNames.contains(groupName)) {
      return true;
    }
    return false;
  }

  /// Checks whether accessing settings is currently restricted.
  bool isSettingsRestricted() {
    if (!_state.isPinSet || !_state.isSettingsLocked) {
      return false;
    }
    return !_state.isSessionUnlocked;
  }

  static String _generateSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Url.encode(bytes);
  }

  static String _hashPin(String pin, String salt) {
    final bytes = utf8.encode('$salt:$pin');
    return sha256.convert(bytes).toString();
  }
}
