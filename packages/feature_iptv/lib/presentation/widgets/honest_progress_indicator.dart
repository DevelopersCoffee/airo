import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import '../../application/providers/channel_loading_progress_provider.dart';

/// Replaces indefinite spinners with counted, honest progress on TV surfaces (#1751).
///
/// Acceptance criteria (#1751):
/// - Replaces indefinite spinners with counted progress ("2,300 / 10,000 channels").
/// - Renders determinate progress bar when total channel count is known.
/// - TV overscan-safe layout with accessible labels.
class HonestProgressIndicator extends StatelessWidget {
  const HonestProgressIndicator({
    super.key,
    required this.progress,
    this.title = 'Preparing Live Channels',
  });

  final PlaylistLoadingProgress progress;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Center(
      key: const ValueKey('tv-honest-progress-indicator'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHigh.withAlpha(230),
            borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
            border: Border.all(color: colorScheme.outlineVariant.withAlpha(100)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AiroSpacing.lg,
              vertical: AiroSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colorScheme.onSurface,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AiroSpacing.md),
                if (progress.fraction != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress.fraction,
                      minHeight: 8,
                      backgroundColor: colorScheme.surfaceContainerHighest,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        colorScheme.primary,
                      ),
                    ),
                  ),
                ] else ...[
                  const SizedBox(
                    width: 32,
                    height: 32,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                ],
                const SizedBox(height: AiroSpacing.md),
                Text(
                  progress.displayStatus,
                  key: const ValueKey('tv-honest-progress-status-text'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (progress.displayCount.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    progress.displayCount,
                    key: const ValueKey('tv-honest-progress-count-text'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact non-blocking badge displayed while rendering progressive channel chunks (#1751).
class HonestProgressBadge extends StatelessWidget {
  const HonestProgressBadge({
    super.key,
    required this.progress,
  });

  final PlaylistLoadingProgress progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Semantics(
      label: 'Channel loading progress: ${progress.displayCount}',
      child: DecoratedBox(
        key: const ValueKey('tv-honest-progress-badge'),
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(200),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: colorScheme.outlineVariant.withAlpha(120)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: progress.fraction,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                progress.displayCount.isNotEmpty
                    ? 'Loading: ${progress.displayCount}'
                    : progress.displayStatus,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
