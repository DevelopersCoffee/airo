import 'package:flutter/material.dart';

import '../theme/airo_theme_tokens.dart';
import '../theme/airo_colors.dart';
import 'airo_channel_artwork.dart';
import 'tv_focusable.dart';

/// A horizontal-rail channel card: 16:9 thumbnail (144×81 by default) with
/// LIVE/quality badges, followed by a name + subtitle.
///
/// Distinct from [AiroChannelCard] (a square grid tile) — this is the card
/// used in horizontally-scrolling rails (e.g. "Top 50 India", "Live Sports").
/// Theme-aware: reads colors from [Theme.of(context)] so it renders
/// correctly under any registered [AppThemeId], not just one palette.
class AiroRailCard extends StatefulWidget {
  const AiroRailCard({
    required this.name,
    super.key,
    this.subtitle,
    this.logoUrl,
    this.initials,
    this.placeholderColor,
    this.quality,
    this.isLive = false,
    this.width = 144,
    this.thumbnailHeight = 81,
    this.onTap,
    this.onLongPress,
    this.onFocus,
    this.onUnfocus,
    this.autofocus = false,
    this.watchProgress,
    this.showResumeBadge = false,
    this.selectLongPressForSecondary = false,
    this.semanticHint,
  });

  final String name;
  final String? subtitle;
  final String? logoUrl;

  /// Fallback text (e.g. channel initials) shown when there's no logo.
  final String? initials;

  /// Background color for the thumbnail area when showing [initials].
  final Color? placeholderColor;

  /// e.g. "HD", "1080p" — shown as a badge in the thumbnail's top-right.
  final String? quality;
  final bool isLive;
  final double width;
  final double thumbnailHeight;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onFocus;
  final VoidCallback? onUnfocus;
  final bool autofocus;
  final double? watchProgress;
  final bool showResumeBadge;
  final bool selectLongPressForSecondary;
  final String? semanticHint;

  @override
  State<AiroRailCard> createState() => _AiroRailCardState();
}

class _AiroRailCardState extends State<AiroRailCard> {
  static const _selectLongPressThreshold = Duration(milliseconds: 500);
  static const _artworkPadding = 14.0;
  static const _badgeReserve = 32.0;

  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = Theme.of(context).extension<AiroThemeTokens>();
    final focusColor = tokens?.success ?? colorScheme.primary;
    final qualityColor = tokens?.warning ?? colorScheme.tertiary;
    // Same family as the artwork wash, so the card reads as one surface that
    // is visibly lifted off the page.
    final raised = Color.lerp(
      colorScheme.surface,
      colorScheme.onSurface,
      0.07,
    )!;

    final hasTopBadge = widget.isLive || widget.quality != null;
    final hasBottomBadge =
        widget.showResumeBadge ||
        (widget.watchProgress != null && widget.watchProgress! > 0);
    final titleColor = _focused
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: 0.88);

    return TvFocusable(
      onSelect: widget.onTap,
      onSecondaryAction: widget.onLongPress,
      selectLongPressThreshold:
          widget.selectLongPressForSecondary && widget.onLongPress != null
          ? _selectLongPressThreshold
          : null,
      onFocus: () {
        setState(() => _focused = true);
        widget.onFocus?.call();
      },
      onUnfocus: () {
        setState(() => _focused = false);
        widget.onUnfocus?.call();
      },
      autofocus: widget.autofocus,
      borderRadius: 12,
      focusColor: focusColor,
      semanticLabel: widget.isLive ? '${widget.name}, live' : widget.name,
      semanticHint: widget.semanticHint ?? 'Press OK to play channel',
      semanticButton: true,
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Container(
          width: widget.width,
          decoration: BoxDecoration(
            color: raised,
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: widget.thumbnailHeight,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    AiroChannelArtwork(
                      logoUrl: widget.logoUrl,
                      name: widget.name,
                      initials: widget.initials,
                      placeholderColor: widget.placeholderColor,
                      padding: EdgeInsets.only(
                        left: _artworkPadding,
                        right: _artworkPadding,
                        top: hasTopBadge ? _badgeReserve : _artworkPadding,
                        bottom: hasBottomBadge
                            ? _badgeReserve
                            : _artworkPadding,
                      ),
                    ),
                    if (widget.isLive)
                      Positioned(top: 7, left: 7, child: _LiveBadge()),
                    if (widget.quality != null)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: _QualityBadge(
                          quality: widget.quality!,
                          color: qualityColor,
                        ),
                      ),
                    if (widget.showResumeBadge)
                      const Positioned(
                        left: 7,
                        bottom: 7,
                        child: _ResumeBadge(),
                      ),
                    if (widget.watchProgress != null &&
                        widget.watchProgress! > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: _WatchProgressBar(
                          progress: widget.watchProgress!,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 11, 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: titleColor,
                        height: 1.2,
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        widget.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const onLive = Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: Color.lerp(AiroColors.live, Colors.black, 0.14),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PulsingDot(color: onLive),
          const SizedBox(width: 3),
          Text(
            'LIVE',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: onLive,
              letterSpacing: 0.9,
            ),
          ),
        ],
      ),
    );
  }
}

class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color});

  final Color color;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    // Built once here (not per-build) so there's exactly one CurvedAnimation
    // to dispose below — creating it inline in build() would leak a fresh
    // instance on every rebuild.
    _curve = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
    _opacity = Tween<double>(begin: 1, end: 0.25).animate(_curve);
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: 5,
        height: 5,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}

class _ResumeBadge extends StatelessWidget {
  const _ResumeBadge();

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final surface = Theme.of(context).colorScheme.surface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: surface.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        'RESUME',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: onSurface,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _WatchProgressBar extends StatelessWidget {
  const _WatchProgressBar({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final clamped = progress.clamp(0.0, 1.0);
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            Container(
              height: 3,
              color: colors.onSurface.withValues(alpha: 0.4),
            ),
            Container(
              height: 3,
              width: constraints.maxWidth * clamped,
              color: colors.primary,
            ),
          ],
        );
      },
    );
  }
}

class _QualityBadge extends StatelessWidget {
  const _QualityBadge({required this.quality, required this.color});

  final String quality;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        quality,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color,
          letterSpacing: 0.7,
        ),
      ),
    );
  }
}
