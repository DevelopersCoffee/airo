import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

/// A square cover with a title and a line under it. The whole card is one
/// button, read out as [semanticLabel].
class BeatsCoverCard extends StatelessWidget {
  const BeatsCoverCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.cover,
    required this.semanticLabel,
    required this.onTap,
    this.isCurrent = false,
    this.circular = false,
  });

  final String title;
  final String subtitle;
  final Widget cover;
  final String semanticLabel;
  final VoidCallback onTap;

  /// Marks the song that is loaded in the player.
  final bool isCurrent;

  /// Centres the text under a round cover, used for artists.
  final bool circular;

  static const double _gap = 8;
  static const double _lineHeight = 1.35;

  /// Height of everything under the cover at the current text size, so grids
  /// and rows can reserve exactly what a card needs.
  static double textHeight(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style, double fallback) =>
        scaler.scale(style?.fontSize ?? fallback) * _lineHeight;
    return (_gap + line(text.titleSmall, 14) + line(text.bodySmall, 12))
            .ceilToDouble() +
        4;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final align = circular ? TextAlign.center : TextAlign.start;

    return Semantics(
      button: true,
      selected: isCurrent,
      label: semanticLabel,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  cover,
                  if (isCurrent)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Container(
                        margin: const EdgeInsets.all(8),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: colors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.graphic_eq,
                          size: 18,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: _gap),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: theme.textTheme.titleSmall?.copyWith(
                height: _lineHeight,
                color: isCurrent ? colors.primary : null,
              ),
            ),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: align,
              style: theme.textTheme.bodySmall?.copyWith(
                height: _lineHeight,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Four covers in a square for a group of songs, or one when there are fewer.
class BeatsMosaicCover extends StatelessWidget {
  const BeatsMosaicCover({super.key, required this.covers});

  /// Title and artwork of each song, in order.
  final List<({String title, String? imageUrl})> covers;

  @override
  Widget build(BuildContext context) {
    if (covers.length < 4) {
      final first = covers.first;
      return AiroCoverArt(title: first.title, imageUrl: first.imageUrl);
    }
    Widget tile(int index) => Expanded(
      child: AiroCoverArt(
        title: covers[index].title,
        imageUrl: covers[index].imageUrl,
        borderRadius: BorderRadius.zero,
      ),
    );
    Widget row(int start) => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [tile(start), tile(start + 1)],
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Column(children: [row(0), row(2)]),
    );
  }
}
