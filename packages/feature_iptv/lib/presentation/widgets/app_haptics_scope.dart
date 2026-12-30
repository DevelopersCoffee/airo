import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_haptics/platform_haptics.dart';

import '../../application/providers/aika_haptics_provider.dart';

/// Turns on touch feedback for a whole app, at the strength the user chose.
class AppHapticsScope extends ConsumerWidget {
  const AppHapticsScope({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Applies the saved strength before the first tap.
    ref.watch(aikaHapticsProvider);
    return AiroTapHaptics(child: child);
  }
}

/// The haptic strength choice, shared by Appearance, Playback and first run.
class HapticStrengthSetting extends ConsumerWidget {
  const HapticStrengthSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AiroHapticStrengthPicker(
      value: ref.watch(aikaHapticStrengthProvider),
      onChanged: (strength) {
        // The picker plays a sample at the new strength.
        AiroTapHaptics.markHandled();
        unawaited(
          ref.read(aikaHapticStrengthProvider.notifier).setStrength(strength),
        );
      },
    );
  }
}
