import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';
import 'airo_network_image.dart';

/// Channel logo tile with a light top-to-bottom wash so dark logos stay
/// readable on TV surfaces. Logos are never cropped and never upscaled past
/// 1.5× their physical pixels.
class AiroChannelArtwork extends StatelessWidget {
  const AiroChannelArtwork({
    super.key,
    this.logoUrl,
    required this.name,
    this.initials,
    this.placeholderColor,
    this.padding = EdgeInsets.zero,
    this.showBackground = true,
  });

  final String? logoUrl;
  final String name;
  final String? initials;
  final Color? placeholderColor;
  final EdgeInsetsGeometry padding;

  /// Whether to paint the tile wash; off when the caller has its own backdrop.
  final bool showBackground;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final washTop = Color.lerp(colors.surface, colors.onSurface, 0.18)!;
    final washBottom = Color.lerp(colors.surface, colors.onSurface, 0.1)!;
    final resolvedInitials =
        initials ?? (name.isNotEmpty ? name[0].toUpperCase() : '?');

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: showBackground
            ? LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [washTop, washBottom],
              )
            : null,
      ),
      child: Padding(
        padding: padding,
        child: logoUrl != null && logoUrl!.isNotEmpty
            ? _Logo(
                url: logoUrl!,
                initials: resolvedInitials,
                placeholderColor: placeholderColor,
                textColor: colors.onSurface,
              )
            : _Initials(
                text: resolvedInitials,
                color: placeholderColor,
                textColor: colors.onSurface,
              ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({
    required this.url,
    required this.initials,
    required this.textColor,
    this.placeholderColor,
  });

  final String url;
  final String initials;
  final Color textColor;
  final Color? placeholderColor;

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final reduceMotion = AiroMotion.isReduced(context);
    final duration = AiroMotion.resolve(context, AiroMotion.standard);

    Widget initialsTile() => _Initials(
      text: initials,
      color: placeholderColor,
      textColor: textColor,
    );

    return AiroNetworkImage(
      url: url,
      fit: BoxFit.scaleDown,
      filterQuality: FilterQuality.medium,
      scale: dpr / 1.5,
      resizePolicy: ResizeImagePolicy.fit,
      errorBuilder: (_, _, _) => initialsTile(),
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded) return child;
        if (reduceMotion) return frame == null ? initialsTile() : child;
        return Stack(
          fit: StackFit.expand,
          children: [
            // Logos are often transparent, so the initials must fade out
            // rather than stay painted behind them.
            AnimatedOpacity(
              opacity: frame == null ? 1 : 0,
              duration: duration,
              child: initialsTile(),
            ),
            AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: duration,
              curve: AiroMotion.emphasis,
              child: child,
            ),
          ],
        );
      },
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials({required this.text, required this.textColor, this.color});

  final String text;
  final Color textColor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: color ?? Colors.transparent,
      child: Center(
        child: Text(
          text,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: textColor.withValues(alpha: 0.88),
            letterSpacing: -0.5,
          ),
        ),
      ),
    );
  }
}
