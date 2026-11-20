import 'dart:convert';

import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('TvRemapProfile & TvInputTrigger (#1620)', () {
    test('default mappings contain expected standard TV actions', () {
      final profile = const TvRemapProfile();

      // Channel navigation
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.channelUp)),
        TvRemapAction.channelUp,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.channelDown)),
        TvRemapAction.channelDown,
      );

      // Color buttons
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.toggleFavorite,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.green)),
        TvRemapAction.openGuide,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.yellow)),
        TvRemapAction.togglePip,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.blue)),
        TvRemapAction.cycleAspectRatio,
      );

      // Dedicated keys
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.guide)),
        TvRemapAction.openGuide,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.info)),
        TvRemapAction.showInfo,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.captions)),
        TvRemapAction.toggleSubtitles,
      );

      // Long-press OK/Select
      expect(
        profile.getAction(
          const TvInputTrigger(key: TvInputKey.select, isLongPress: true),
        ),
        TvRemapAction.showInfo,
      );
    });

    test('system-reserved keys (back/home) cannot be remapped', () {
      final profile = const TvRemapProfile();

      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.back)),
        TvRemapAction.none,
      );
      expect(
        profile.getAction(const TvInputTrigger(key: TvInputKey.home)),
        TvRemapAction.none,
      );

      expect(
        () => profile.withRemap(
          const TvInputTrigger(key: TvInputKey.back),
          TvRemapAction.toggleFavorite,
        ),
        throwsArgumentError,
      );
      expect(
        () => profile.withRemap(
          const TvInputTrigger(key: TvInputKey.home),
          TvRemapAction.openGuide,
        ),
        throwsArgumentError,
      );
    });

    test('custom remapping overrides default action', () {
      final initial = const TvRemapProfile();
      final updated = initial.withRemap(
        const TvInputTrigger(key: TvInputKey.red),
        TvRemapAction.openMultiView,
      );

      expect(
        updated.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.openMultiView,
      );
      // Other keys remain unchanged
      expect(
        updated.getAction(const TvInputTrigger(key: TvInputKey.green)),
        TvRemapAction.openGuide,
      );
    });

    test('profile serializes to JSON and round-trips correctly', () {
      final profile = const TvRemapProfile(profileId: 'bedroom_tv').withRemap(
        const TvInputTrigger(key: TvInputKey.yellow),
        TvRemapAction.openQuickSearch,
      );

      final jsonMap = profile.toJson();
      final reconstructed = TvRemapProfile.fromJson(jsonMap);

      expect(reconstructed.profileId, 'bedroom_tv');
      expect(
        reconstructed.getAction(const TvInputTrigger(key: TvInputKey.yellow)),
        TvRemapAction.openQuickSearch,
      );
      expect(
        reconstructed.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.toggleFavorite,
      );
    });
  });

  group('TvRemapCoordinator & Provider (#1620)', () {
    test('coordinator persists profile across SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      const coordinator = TvRemapCoordinator();

      final profile = const TvRemapProfile().withRemap(
        const TvInputTrigger(key: TvInputKey.blue),
        TvRemapAction.toggleMute,
      );
      await coordinator.saveProfile(prefs, profile);

      final loaded = coordinator.loadProfile(prefs);
      expect(
        loaded.getAction(const TvInputTrigger(key: TvInputKey.blue)),
        TvRemapAction.toggleMute,
      );

      // Reset
      await coordinator.resetProfile(prefs);
      final resetLoaded = coordinator.loadProfile(prefs);
      expect(
        resetLoaded.getAction(const TvInputTrigger(key: TvInputKey.blue)),
        TvRemapAction.cycleAspectRatio,
      );
    });

    test('TvRemapProfileNotifier updates state and saves to storage', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final rootContainer = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(rootContainer.dispose);

      final initial = rootContainer.read(tvRemapProfileProvider);
      expect(
        initial.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.toggleFavorite,
      );

      await rootContainer.read(tvRemapProfileProvider.notifier).remap(
            const TvInputTrigger(key: TvInputKey.red),
            TvRemapAction.toggleSubtitles,
          );

      final modified = rootContainer.read(tvRemapProfileProvider);
      expect(
        modified.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.toggleSubtitles,
      );

      // Verify stored in SharedPreferences
      final raw = prefs.getString('${TvRemapCoordinator.remapProfilePrefix}default');
      expect(raw, isNotNull);
      final decoded = jsonDecode(raw!) as Map<String, dynamic>;
      expect(decoded['mappings']['red:short'], 'toggleSubtitles');

      // Reset to defaults
      await rootContainer.read(tvRemapProfileProvider.notifier).resetToDefaults();
      final reset = rootContainer.read(tvRemapProfileProvider);
      expect(
        reset.getAction(const TvInputTrigger(key: TvInputKey.red)),
        TvRemapAction.toggleFavorite,
      );
    });
  });
}
