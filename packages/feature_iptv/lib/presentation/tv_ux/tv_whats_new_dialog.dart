import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/iptv_providers.dart'
    show sharedPreferencesProvider;
import '../../application/services/whats_new_coordinator.dart';

/// TV dialog automatically displayed once after each application version update (#1624).
///
/// Highlights major features and fixes, fully navigable with TV remote D-pad.
class TvWhatsNewDialog extends StatelessWidget {
  const TvWhatsNewDialog({
    super.key,
    this.entry,
  });

  final ChangelogEntry? entry;

  /// Checks if the current version changelog has been seen, and shows this dialog if not.
  ///
  /// Returns `true` if the dialog was triggered and presented, `false` otherwise.
  static Future<bool> maybeShow(
    BuildContext context,
    WidgetRef ref, {
    String? targetVersion,
  }) async {
    try {
      final coordinator = ref.read(whatsNewCoordinatorProvider);
      final prefs = ref.read(sharedPreferencesProvider);

      if (!coordinator.shouldShowWhatsNew(prefs, targetVersion: targetVersion)) {
        return false;
      }

      await coordinator.markWhatsNewSeen(prefs, targetVersion: targetVersion);

      if (!context.mounted) return false;

      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => const TvWhatsNewDialog(),
      );

      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = entry ?? latestAiroTvChangelogEntry;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (item == null) {
      return const SizedBox.shrink();
    }

    return Dialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.new_releases_outlined,
                    color: colorScheme.primary,
                    size: 32,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          "What's New in Aika Stream",
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        Text(
                          'Version ${item.version} · ${item.releaseDate}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),
              Text(
                item.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.separated(
                  itemCount: item.highlights.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final highlight = item.highlights[index];
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '• ',
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            highlight,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.85,
                              ),
                              height: 1.3,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 20),
              Align(
                alignment: Alignment.centerRight,
                child: TvFocusable(
                  key: const ValueKey('whats_new_dismiss_button'),
                  autofocus: true,
                  onSelect: () => Navigator.of(context).pop(),
                  semanticLabel: 'Dismiss What\'s New',
                  semanticButton: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 24,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Got It',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: colorScheme.onPrimary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
