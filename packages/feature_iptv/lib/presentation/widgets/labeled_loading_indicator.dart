import 'package:flutter/material.dart';

/// Centered spinner that always names the work in progress.
///
/// [progressText] / [progress] are shown only when the caller already knows
/// them (counts or a 0..1 fraction). Missing progress keeps the label alone —
/// this never invents a percentage.
class LabeledLoadingIndicator extends StatelessWidget {
  const LabeledLoadingIndicator({
    super.key,
    required this.label,
    this.progressText,
    this.progress,
    this.color,
  });

  /// What is loading, e.g. `Loading channels...` or `Buffering stream...`.
  final String label;

  /// Optional count/percent copy already known to the caller.
  final String? progressText;

  /// Optional determinate fraction in `0..1` when the existing state has it.
  final double? progress;

  /// Override for dark video overlays; defaults to the theme on-surface color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final foreground = color ?? theme.colorScheme.onSurface;
    final hasDeterminate = progress != null && progress! >= 0 && progress! <= 1;

    return Semantics(
      label: [
        label,
        if (progressText != null && progressText!.isNotEmpty) progressText,
      ].join(' '),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 40,
                height: 40,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  value: hasDeterminate ? progress : null,
                  color: foreground,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                label,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
              ),
              if (progressText != null && progressText!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  progressText!,
                  key: const ValueKey('labeled-loading-progress'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
