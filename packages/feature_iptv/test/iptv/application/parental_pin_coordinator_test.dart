import 'package:core_data/core_data.dart';
import 'package:feature_iptv/application/services/parental_pin_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SecureStore secureStore;
  late SharedPreferences prefs;
  late ParentalPinCoordinator coordinator;

  setUp(() async {
    secureStore = InMemorySecureStore();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    coordinator = ParentalPinCoordinator(
      secureStore: secureStore,
      prefs: prefs,
    );
    await coordinator.initialize();
  });

  group('ParentalPinCoordinator (#1625)', () {
    test('initializes with no PIN configured', () {
      expect(coordinator.state.isPinSet, isFalse);
      expect(coordinator.state.isSettingsLocked, isFalse);
      expect(coordinator.state.lockedChannelIds, isEmpty);
      expect(coordinator.state.isSessionUnlocked, isFalse);
    });

    test('sets PIN with salted hash and never stores plaintext in SecureStore', () async {
      const pin = '4321';
      await coordinator.setPin(pin);

      expect(coordinator.state.isPinSet, isTrue);
      expect(coordinator.state.isSessionUnlocked, isTrue);

      final storedHash = await secureStore.read(key: 'parental_pin.hash');
      final storedSalt = await secureStore.read(key: 'parental_pin.salt');

      expect(storedHash, isNotNull);
      expect(storedSalt, isNotNull);
      // Critical Security Check: PIN must NOT be stored in plaintext
      expect(storedHash, isNot(contains(pin)));
      expect(storedSalt, isNot(contains(pin)));
      expect(storedHash!.length, 64); // SHA-256 hex digest length
    });

    test('verifyPin validates correct PIN and resets attempt counters', () async {
      await coordinator.setPin('1234');
      coordinator.lockSession();
      expect(coordinator.state.isSessionUnlocked, isFalse);

      final wrongResult = await coordinator.verifyPin('9999');
      expect(wrongResult, isFalse);
      expect(coordinator.state.failedAttempts, 1);
      expect(coordinator.state.isSessionUnlocked, isFalse);

      final correctResult = await coordinator.verifyPin('1234');
      expect(correctResult, isTrue);
      expect(coordinator.state.failedAttempts, 0);
      expect(coordinator.state.isSessionUnlocked, isTrue);
    });

    test('5 consecutive failures triggers a 30-second lockout', () async {
      await coordinator.setPin('1234');
      coordinator.lockSession();

      for (var i = 0; i < 4; i++) {
        expect(await coordinator.verifyPin('0000'), isFalse);
        expect(coordinator.state.isLockedOut, isFalse);
      }

      // 5th failed attempt triggers lockout
      expect(await coordinator.verifyPin('0000'), isFalse);
      expect(coordinator.state.isLockedOut, isTrue);
      expect(coordinator.state.failedAttempts, 5);

      // Subsequent attempt is rejected immediately while locked out
      expect(await coordinator.verifyPin('1234'), isFalse);
    });

    test('changePin updates PIN only when old PIN is verified', () async {
      await coordinator.setPin('1111');
      coordinator.lockSession();

      final failChange = await coordinator.changePin(
        oldPin: '0000',
        newPin: '2222',
      );
      expect(failChange, isFalse);
      expect(await coordinator.verifyPin('2222'), isFalse);

      final successChange = await coordinator.changePin(
        oldPin: '1111',
        newPin: '2222',
      );
      expect(successChange, isTrue);
      coordinator.lockSession();
      expect(await coordinator.verifyPin('2222'), isTrue);
    });

    test('clearPin removes all stored credentials and unlocks settings', () async {
      await coordinator.setPin('1234');
      await coordinator.setSettingsLockEnabled(true);

      await coordinator.clearPin();

      expect(coordinator.state.isPinSet, isFalse);
      expect(coordinator.state.isSettingsLocked, isFalse);
      expect(await secureStore.containsKey(key: 'parental_pin.hash'), isFalse);
      expect(await secureStore.containsKey(key: 'parental_pin.salt'), isFalse);
    });

    test('per-channel lock toggle adds/removes channels and restricts playback', () async {
      await coordinator.setPin('1234');
      coordinator.lockSession();

      expect(coordinator.isChannelLocked('channel-101'), isFalse);

      await coordinator.toggleChannelLock('channel-101');
      expect(coordinator.state.lockedChannelIds, contains('channel-101'));
      expect(coordinator.isChannelLocked('channel-101'), isTrue);

      // Other channel remains unlocked
      expect(coordinator.isChannelLocked('channel-102'), isFalse);

      // Unlocking session allows watching locked channel
      await coordinator.verifyPin('1234');
      expect(coordinator.isChannelLocked('channel-101'), isFalse);

      // Relocking restores restriction
      coordinator.lockSession();
      expect(coordinator.isChannelLocked('channel-101'), isTrue);

      // Toggle off removes lock
      await coordinator.toggleChannelLock('channel-101');
      expect(coordinator.isChannelLocked('channel-101'), isFalse);
    });

    test('settings lock survives simulated app restart', () async {
      await coordinator.setPin('5555');
      await coordinator.setSettingsLockEnabled(true);
      await coordinator.toggleChannelLock('ch-adult');
      coordinator.lockSession();

      expect(coordinator.isSettingsRestricted(), isTrue);

      // Simulate app restart by constructing fresh coordinator with same stores
      final freshCoordinator = ParentalPinCoordinator(
        secureStore: secureStore,
        prefs: prefs,
      );
      final reloadedState = await freshCoordinator.initialize();

      expect(reloadedState.isPinSet, isTrue);
      expect(reloadedState.isSettingsLocked, isTrue);
      expect(reloadedState.lockedChannelIds, contains('ch-adult'));
      expect(freshCoordinator.isSettingsRestricted(), isTrue);
      expect(freshCoordinator.isChannelLocked('ch-adult'), isTrue);

      // Correct PIN unlocks session
      expect(await freshCoordinator.verifyPin('5555'), isTrue);
      expect(freshCoordinator.isSettingsRestricted(), isFalse);
      expect(freshCoordinator.isChannelLocked('ch-adult'), isFalse);
    });
  });
}
