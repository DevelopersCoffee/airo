import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

/// A destination shown cover first: artwork, then its name and one line on
/// what it does. Uses the same generated covers as Beats.
class MindCoverTile extends StatelessWidget {
  const MindCoverTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
    this.coverAspectRatio = 1.5,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  /// Width of the cover divided by its height.
  final double coverAspectRatio;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visual = AiroVisualTokens.of(context);

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: visual.mediumRadius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AspectRatio(
              aspectRatio: coverAspectRatio,
              child: AiroCoverArt(
                title: title,
                icon: icon,
                borderRadius: visual.mediumRadius,
              ),
            ),
            const SizedBox(height: 8),
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lays [tiles] out in equal columns, as many as fit.
///
/// Rows size to their tallest tile rather than to a fixed height, so larger
/// text sizes never clip.
class MindCoverGrid extends StatelessWidget {
  const MindCoverGrid({super.key, required this.tiles});

  final List<Widget> tiles;

  static const double _gap = 12;
  static const double _minTileWidth = 150;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = ((constraints.maxWidth + _gap) / (_minTileWidth + _gap))
            .floor()
            .clamp(1, 4);
        return Column(
          children: [
            for (var start = 0; start < tiles.length; start += columns) ...[
              if (start > 0) const SizedBox(height: 20),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: _gap),
                    Expanded(
                      child: start + column < tiles.length
                          ? tiles[start + column]
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}
