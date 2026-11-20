import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Coordinates visibility of the in-app release notes / changelog (#1624).
///
/// Ensures the "What's New" dialog is auto-shown once per version bump and
/// remains dismissible and accessible from settings at any time.
class WhatsNewCoordinator {
  const WhatsNewCoordinator();

  static const String lastSeenVersionKey = 'last_seen_changelog_version';

  /// Determines whether the changelog dialog should be auto-shown for [targetVersion].
  ///
  /// Defaults [targetVersion] to the newest entry in [defaultAiroTvChangelog].
  bool shouldShowWhatsNew(
    SharedPreferences prefs, {
    String? targetVersion,
  }) {
    final target = targetVersion ?? latestAiroTvChangelogEntry?.version;
    if (target == null || target.isEmpty) return false;
    final lastSeen = prefs.getString(lastSeenVersionKey);
    return lastSeen != target;
  }

  /// Marks [targetVersion] as seen so the dialog will not auto-prompt again
  /// until the next version bump.
  Future<void> markWhatsNewSeen(
    SharedPreferences prefs, {
    String? targetVersion,
  }) async {
    final target = targetVersion ?? latestAiroTvChangelogEntry?.version;
    if (target == null || target.isEmpty) return;
    await prefs.setString(lastSeenVersionKey, target);
  }

  /// Clears the last seen version state (used in testing or debugging).
  Future<void> clearWhatsNewSeen(SharedPreferences prefs) async {
    await prefs.remove(lastSeenVersionKey);
  }
}

final whatsNewCoordinatorProvider = Provider<WhatsNewCoordinator>(
  (ref) => const WhatsNewCoordinator(),
);
