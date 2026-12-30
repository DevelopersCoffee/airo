import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether this install still has to show the welcome screens.
///
/// Only a first launch shows them. An install that already holds settings is
/// an update, and its user knows the app.
class OnboardingController extends StateNotifier<bool> {
  OnboardingController.notNeeded() : _preferences = null, super(false);

  OnboardingController.fromPreferences(SharedPreferences preferences)
    : _preferences = preferences,
      super(_isNeeded(preferences)) {
    // Startup fills the preferences right after this, so a first launch that
    // is closed half way has to be remembered.
    if (state) unawaited(preferences.setString(storageKey, _pending));
  }

  static const storageKey = 'airo_onboarding';
  static const done = 'done';
  static const _pending = 'pending';

  final SharedPreferences? _preferences;

  static bool _isNeeded(SharedPreferences preferences) {
    // Browser visitors go straight to the app.
    if (kIsWeb) return false;
    final saved = preferences.getString(storageKey);
    if (saved != null) return saved == _pending;
    return preferences.getKeys().isEmpty;
  }

  void complete() {
    state = false;
    unawaited(_preferences?.setString(storageKey, done));
  }
}

/// The app entrypoints override this with the saved state.
final onboardingNeededProvider =
    StateNotifierProvider<OnboardingController, bool>(
      (ref) => OnboardingController.notNeeded(),
    );
