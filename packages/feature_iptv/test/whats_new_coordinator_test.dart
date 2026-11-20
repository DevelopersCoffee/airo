import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late WhatsNewCoordinator coordinator;

  setUp(() {
    coordinator = const WhatsNewCoordinator();
    SharedPreferences.setMockInitialValues({});
  });

  group('WhatsNewCoordinator', () {
    test('returns true on fresh install when version is unrecorded', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(
        coordinator.shouldShowWhatsNew(prefs, targetVersion: '0.0.6'),
        isTrue,
      );
    });

    test('returns false after version is marked as seen', () async {
      final prefs = await SharedPreferences.getInstance();
      await coordinator.markWhatsNewSeen(prefs, targetVersion: '0.0.6');
      expect(
        coordinator.shouldShowWhatsNew(prefs, targetVersion: '0.0.6'),
        isFalse,
      );
    });

    test('returns true when a version bump occurs', () async {
      final prefs = await SharedPreferences.getInstance();
      await coordinator.markWhatsNewSeen(prefs, targetVersion: '0.0.5');

      expect(
        coordinator.shouldShowWhatsNew(prefs, targetVersion: '0.0.6'),
        isTrue,
      );
    });

    test('clearWhatsNewSeen resets seen status', () async {
      final prefs = await SharedPreferences.getInstance();
      await coordinator.markWhatsNewSeen(prefs, targetVersion: '0.0.6');
      expect(
        coordinator.shouldShowWhatsNew(prefs, targetVersion: '0.0.6'),
        isFalse,
      );

      await coordinator.clearWhatsNewSeen(prefs);
      expect(
        coordinator.shouldShowWhatsNew(prefs, targetVersion: '0.0.6'),
        isTrue,
      );
    });

    test('defaults to latestAiroTvChangelogEntry version when omitted', () async {
      final prefs = await SharedPreferences.getInstance();
      expect(coordinator.shouldShowWhatsNew(prefs), isTrue);

      await coordinator.markWhatsNewSeen(prefs);
      expect(coordinator.shouldShowWhatsNew(prefs), isFalse);
    });
  });
}
