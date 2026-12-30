import 'package:flutter/material.dart';

import 'airo_display_profile.dart';

/// Application typography styles
abstract final class AiroTypography {
  /// Figtree, bundled in this package so every flavor gets it. Scripts it
  /// lacks (Devanagari, Cyrillic) fall back to the system font.
  static const String fontFamily = 'packages/core_ui/Figtree';

  // Display styles
  static const TextStyle displayLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 57,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.12,
  );

  static const TextStyle displayMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 45,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.16,
  );

  static const TextStyle displaySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 36,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.22,
  );

  // Headline styles
  static const TextStyle headlineLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 32,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.25,
  );

  static const TextStyle headlineMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 28,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.29,
  );

  static const TextStyle headlineSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 24,
    fontWeight: FontWeight.w400,
    letterSpacing: 0,
    height: 1.33,
  );

  // Title styles
  static const TextStyle titleLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w500,
    letterSpacing: 0,
    height: 1.27,
  );

  static const TextStyle titleMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.15,
    height: 1.5,
  );

  static const TextStyle titleSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.43,
  );

  // Body styles
  static const TextStyle bodyLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 16,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.5,
    height: 1.5,
  );

  static const TextStyle bodyMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.25,
    height: 1.43,
  );

  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    letterSpacing: 0.4,
    height: 1.33,
  );

  // Label styles
  static const TextStyle labelLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 14,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.1,
    height: 1.43,
  );

  static const TextStyle labelMedium = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.33,
  );

  static const TextStyle labelSmall = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.5,
    height: 1.45,
  );

  /// Creates a TextTheme from the defined styles
  static TextTheme get textTheme => const TextTheme(
    displayLarge: displayLarge,
    displayMedium: displayMedium,
    displaySmall: displaySmall,
    headlineLarge: headlineLarge,
    headlineMedium: headlineMedium,
    headlineSmall: headlineSmall,
    titleLarge: titleLarge,
    titleMedium: titleMedium,
    titleSmall: titleSmall,
    bodyLarge: bodyLarge,
    bodyMedium: bodyMedium,
    bodySmall: bodySmall,
    labelLarge: labelLarge,
    labelMedium: labelMedium,
    labelSmall: labelSmall,
  );

  /// Per-[AiroDisplayProfile] uniform font-size multiplier, calibrated so
  /// [TextTheme.headlineLarge] (the semantic "Display L" reference) lands on
  /// the documented physical size: compact=32, tablet=42, tv=56,
  /// largeDisplay=64. `standard`/`highContrast` keep the compact baseline;
  /// `accessible` applies a flat floor bump independent of screen size.
  static const Map<AiroDisplayProfile, double> _scaleFactors = {
    AiroDisplayProfile.compact: 1.0,
    AiroDisplayProfile.standard: 1.0,
    AiroDisplayProfile.tablet: 1.3125,
    AiroDisplayProfile.tv: 1.75,
    AiroDisplayProfile.largeDisplay: 2.0,
    AiroDisplayProfile.accessible: 1.2,
    AiroDisplayProfile.highContrast: 1.0,
  };

  /// The font-size multiplier for the display environment of [context].
  ///
  /// Apply to an *existing* [TextTheme] via `.apply(fontSizeFactor: ...)` so
  /// the active theme's font family/colors are preserved — scaling is a
  /// separate axis from theme identity. See [AiroDisplayScale].
  static double scaleFactorOf(BuildContext context) {
    final profile = AiroDisplayProfile.resolve(context);
    return _scaleFactors[profile] ?? 1.0;
  }

  /// Resolves Airo's own base [textTheme] scaled for the display environment
  /// of [context]. Use this when a widget wants Airo's semantic type ramp
  /// directly (no existing theme to preserve) — e.g.
  /// `AiroTypography.of(context).displayMedium`. To scale an existing
  /// theme's `TextTheme` in place instead, use [scaleFactorOf].
  static TextTheme of(BuildContext context) {
    return textTheme.apply(fontSizeFactor: scaleFactorOf(context));
  }
}
