import 'dart:convert';

import 'package:core_ui/core_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/remote_remap_models.dart';

/// Coordinates persistence and resolution of physical remote buttons and
/// keyboard shortcut remappings per device profile (#1620).
class TvRemapCoordinator {
  const TvRemapCoordinator();

  static const String remapProfilePrefix = 'airo_tv_remap_profile_';

  /// Loads the persisted [TvRemapProfile] for [profileId] from [prefs].
  TvRemapProfile loadProfile(
    SharedPreferences prefs, {
    String profileId = 'default',
  }) {
    final raw = prefs.getString('$remapProfilePrefix$profileId');
    if (raw == null || raw.isEmpty) {
      return TvRemapProfile(profileId: profileId);
    }
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return TvRemapProfile.fromJson(decoded);
    } catch (_) {
      return TvRemapProfile(profileId: profileId);
    }
  }

  /// Persists [profile] to [prefs].
  Future<void> saveProfile(
    SharedPreferences prefs,
    TvRemapProfile profile,
  ) async {
    final raw = jsonEncode(profile.toJson());
    await prefs.setString('$remapProfilePrefix${profile.profileId}', raw);
  }

  /// Resets the profile for [profileId] back to defaults.
  Future<void> resetProfile(
    SharedPreferences prefs, {
    String profileId = 'default',
  }) async {
    await prefs.remove('$remapProfilePrefix$profileId');
  }

  /// Resolves the configured [TvRemapAction] for [key] and [isLongPress].
  TvRemapAction resolveAction(
    TvRemapProfile profile,
    TvInputKey key, {
    bool isLongPress = false,
  }) {
    final trigger = TvInputTrigger(key: key, isLongPress: isLongPress);
    return profile.getAction(trigger);
  }
}
