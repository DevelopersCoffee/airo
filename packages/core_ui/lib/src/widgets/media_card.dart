import 'package:flutter/material.dart';

import 'airo_rail_card.dart';

/// Presentation variants for [MediaCard].
///
/// One card component serves every content type (spec §4.2): variant
/// controls size, aspect, and badge set — never a separate widget per
/// content type. Additional variants (portrait, continueWatching) are
/// added here when the first call site needs them.
enum MediaCardVariant {
  /// Small rail card (140×84 thumbnail area).
  compact,

  /// Default landscape rail/poster card ([landscapeWidth] × [landscapeThumbHeight]).
  standard,

  /// Large featured banner card (320×180 thumbnail area).
  hero,

  /// Standard size with the pulsing LIVE badge forced on.
  live,

  /// Continue Watching: landscape tile with optional progress + RESUME badge.
  continueWatching,
}

/// The single reusable media card: channel, movie, show — one widget.
///
/// Wraps [AiroRailCard] (which owns the visual treatment: focus scaling,
/// badges, initials fallback) and maps [variant] to concrete dimensions.
class MediaCard extends StatelessWidget {
  const MediaCard({
    required this.name,
    super.key,
    this.variant = MediaCardVariant.standard,
    this.subtitle,
    this.logoUrl,
    this.initials,
    this.placeholderColor,
    this.quality,
    this.isLive = false,
    this.onTap,
    this.onLongPress,
    this.onFocus,
    this.onUnfocus,
    this.autofocus = false,
    this.watchProgress,
    this.showResumeBadge = false,
    this.selectLongPressForSecondary = false,
  });

  /// Shared 16:9 landscape size for TV Home / Continue Watching / Movies /
  /// Favorites / channel-grid posters. Phone compact & horizontal tiles do not
  /// use these fixed dimensions.
  static const double landscapeWidth = 144;
  static const double landscapeThumbHeight = 81;

  /// Name/subtitle block allowance used by [railHeightFor] (title 14 / subtitle
  /// 12 with card padding). Kept as one constant so rails and grids stay in
  /// lockstep with [AiroRailCard] typography.
  static const double landscapeTextBlockHeight = 64;

  final String name;
  final MediaCardVariant variant;
  final String? subtitle;
  final String? logoUrl;
  final String? initials;
  final Color? placeholderColor;
  final String? quality;
  final bool isLive;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onFocus;
  final VoidCallback? onUnfocus;
  final bool autofocus;

  /// Fraction watched in `[0, 1]`; drawn on [MediaCardVariant.continueWatching].
  final double? watchProgress;

  /// Shows a RESUME pill on the thumbnail (Continue Watching rows).
  final bool showResumeBadge;

  /// When true, remote Select/OK long-press routes to [onLongPress].
  final bool selectLongPressForSecondary;

  /// (width, thumbnailHeight) for each [MediaCardVariant].
  static (double, double) _dimensionsFor(MediaCardVariant variant) =>
      switch (variant) {
        MediaCardVariant.compact => (140.0, 84.0),
        MediaCardVariant.standard ||
        MediaCardVariant.live ||
        MediaCardVariant.continueWatching => (
          landscapeWidth,
          landscapeThumbHeight,
        ),
        MediaCardVariant.hero => (320.0, 180.0),
      };

  /// Public accessors for grid/rail call sites that need the shared size
  /// without re-deriving from a variant.
  static (double, double) dimensionsFor(MediaCardVariant variant) =>
      _dimensionsFor(variant);

  /// The [AiroRail.railHeight] a rail hosting this variant needs to avoid
  /// overflow: thumbnail height plus the name/subtitle text block.
  static double railHeightFor(MediaCardVariant variant) {
    final thumb = _dimensionsFor(variant).$2;
    return switch (variant) {
      MediaCardVariant.compact => thumb + landscapeTextBlockHeight,
      MediaCardVariant.standard ||
      MediaCardVariant.live ||
      MediaCardVariant.continueWatching => thumb + landscapeTextBlockHeight,
      MediaCardVariant.hero => thumb + landscapeTextBlockHeight,
    };
  }

  @override
  Widget build(BuildContext context) {
    final (width, thumbnailHeight) = _dimensionsFor(variant);
    return AiroRailCard(
      name: name,
      subtitle: subtitle,
      logoUrl: logoUrl,
      initials: initials,
      placeholderColor: placeholderColor,
      quality: quality,
      isLive: isLive || variant == MediaCardVariant.live,
      width: width,
      thumbnailHeight: thumbnailHeight,
      onTap: onTap,
      onLongPress: onLongPress,
      onFocus: onFocus,
      onUnfocus: onUnfocus,
      autofocus: autofocus,
      watchProgress: variant == MediaCardVariant.continueWatching
          ? watchProgress
          : null,
      showResumeBadge:
          variant == MediaCardVariant.continueWatching && showResumeBadge,
      selectLongPressForSecondary: selectLongPressForSecondary,
      semanticHint: variant == MediaCardVariant.continueWatching
          ? 'Press OK to resume. Long press OK to remove from continue watching.'
          : null,
    );
  }
}
