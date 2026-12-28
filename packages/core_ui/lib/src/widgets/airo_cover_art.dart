import 'package:flutter/material.dart';

import '../theme/airo_motion.dart';
import 'airo_network_image.dart';

/// Picture-led artwork tile: an album cover, an artist, or a destination.
///
/// Shows [imageUrl] when there is one. While it loads, when it fails, and when
/// there is no artwork at all, it shows one generated cover: a colour derived
/// from [title] with its initials (or [icon]) on top. The same title always
/// gets the same colour, on every device and launch.
///
/// Fills the space its parent gives it. It is decorative by default, because
/// the title is normally written next to it; pass [semanticLabel] when it is
/// the only thing naming the item.
class AiroCoverArt extends StatelessWidget {
  const AiroCoverArt({
    super.key,
    required this.title,
    this.imageUrl,
    this.icon,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.semanticLabel,
  });

  final String title;
  final String? imageUrl;

  /// Drawn on the generated cover instead of the initials.
  final IconData? icon;
  final BorderRadius borderRadius;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final generated = _GeneratedCover(title: title, icon: icon);
    final url = imageUrl?.trim() ?? '';

    final cover = ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox.expand(
        child: url.isEmpty
            ? generated
            : AiroNetworkImage(
                url: url,
                fit: BoxFit.cover,
                persist: true,
                filterQuality: FilterQuality.medium,
                // `fit` keeps the picture's own proportions; the default
                // squashes non-square artwork into the decode box.
                resizePolicy: ResizeImagePolicy.fit,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => generated,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded) return child;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      generated,
                      AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: AiroMotion.resolve(
                          context,
                          AiroMotion.standard,
                        ),
                        child: child,
                      ),
                    ],
                  );
                },
              ),
      ),
    );

    final label = semanticLabel;
    if (label == null) return ExcludeSemantics(child: cover);
    return Semantics(
      image: true,
      label: label,
      child: ExcludeSemantics(child: cover),
    );
  }

  /// One or two letters standing in for [title]: the first letter of its first
  /// two words, or the first letter of a single word.
  static String initialsFor(String title) {
    final words = title
        .trim()
        .split(RegExp(r'\s+'))
        // Skips punctuation-only words such as "&" and "-".
        .where((word) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(word))
        .take(2);
    final letters = words.map(
      (word) => RegExp(
        r'[\p{L}\p{N}]\p{M}*',
        unicode: true,
      ).firstMatch(word)!.group(0)!.toUpperCase(),
    );
    return letters.isEmpty ? '?' : letters.join();
  }

  /// The two gradient colours of the generated cover for [title].
  ///
  /// Dark enough at every hue for white initials to stay readable.
  static (Color, Color) coloursFor(String title) {
    // FNV-1a. String.hashCode is not stable between the VM and the web.
    var hash = 0x811c9dc5;
    for (final unit in title.trim().toLowerCase().codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    final hue = (hash % 360).toDouble();
    return (
      HSLColor.fromAHSL(1, hue, 0.48, 0.34).toColor(),
      HSLColor.fromAHSL(1, (hue + 38) % 360, 0.55, 0.17).toColor(),
    );
  }
}

class _GeneratedCover extends StatelessWidget {
  const _GeneratedCover({required this.title, this.icon});

  final String title;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (light, dark) = AiroCoverArt.coloursFor(title);
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide;
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [light, dark],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // A soft disc gives the flat colour some depth at large sizes.
              Positioned(
                right: -side * 0.28,
                top: -side * 0.28,
                width: side,
                height: side,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0x14FFFFFF),
                  ),
                ),
              ),
              Center(
                child: icon != null
                    ? Icon(icon, size: side * 0.42, color: Colors.white)
                    : Text(
                        AiroCoverArt.initialsFor(title),
                        // Artwork, not body text: it scales with the tile.
                        textScaler: TextScaler.noScaling,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: side * 0.36,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: Colors.white,
                        ),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
