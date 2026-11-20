import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/providers/remote_remap_providers.dart';

/// TV settings section for remapping remote buttons and keyboard shortcuts (#1620).
///
/// Fully leanback-navigable via [TvFocusable] with guaranteed system-reserved
/// key preservation (back/home/navigation) and per-device profile persistence.
class TvRemoteRemapSection extends ConsumerWidget {
  const TvRemoteRemapSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(tvRemapProfileProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Remote & Keyboard Remapping',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Customize actions for physical remote buttons, color keys, and long-press shortcuts. Persisted per-device.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            TvFocusable(
              key: const ValueKey('tv-remap-reset-defaults-button'),
              onSelect: () => ref
                  .read(tvRemapProfileProvider.notifier)
                  .resetToDefaults(),
              semanticLabel: 'Reset remote mappings to defaults',
              semanticButton: true,
              child: InkWell(
                onTap: () => ref
                    .read(tvRemapProfileProvider.notifier)
                    .resetToDefaults(),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colorScheme.outlineVariant),
                    color: colorScheme.surfaceContainerHigh,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh, size: 18, color: colorScheme.onSurface),
                      const SizedBox(width: 8),
                      Text(
                        'Reset to Defaults',
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          'CONFIGURABLE BUTTONS & SHORTCUTS',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colorScheme.primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        for (final trigger in TvRemapProfile.standardTriggers)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TriggerRemapTile(
              trigger: trigger,
              action: profile.getAction(trigger),
              onSelect: () => _showRemapDialog(context, ref, trigger, profile),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          'SYSTEM-RESERVED KEYS (PROTECTED)',
          style: theme.textTheme.labelMedium?.copyWith(
            color: colorScheme.outline,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        const _SystemReservedTile(
          name: 'Back Button',
          role: 'Navigates back / exits playback & dialogs',
          icon: Icons.arrow_back,
        ),
        const SizedBox(height: 8),
        const _SystemReservedTile(
          name: 'Home Button',
          role: 'Returns to TV device launcher / Android TV home',
          icon: Icons.home,
        ),
        const SizedBox(height: 8),
        const _SystemReservedTile(
          name: 'D-Pad Directional Arrows (Up, Down, Left, Right)',
          role: 'Spatial focus navigation across all TV UI surfaces',
          icon: Icons.gamepad_outlined,
        ),
      ],
    );
  }

  Future<void> _showRemapDialog(
    BuildContext context,
    WidgetRef ref,
    TvInputTrigger trigger,
    TvRemapProfile profile,
  ) async {
    final selectedAction = await showDialog<TvRemapAction>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => _RemapActionSelectionDialog(
        trigger: trigger,
        currentAction: profile.getAction(trigger),
      ),
    );

    if (selectedAction != null) {
      await ref
          .read(tvRemapProfileProvider.notifier)
          .remap(trigger, selectedAction);
    }
  }
}

class _TriggerRemapTile extends StatelessWidget {
  const _TriggerRemapTile({
    required this.trigger,
    required this.action,
    required this.onSelect,
  });

  final TvInputTrigger trigger;
  final TvRemapAction action;
  final VoidCallback onSelect;

  Color? _colorIndicatorFor(TvInputKey key) {
    return switch (key) {
      TvInputKey.red => Colors.red.shade400,
      TvInputKey.green => Colors.green.shade400,
      TvInputKey.yellow => Colors.amber.shade400,
      TvInputKey.blue => Colors.blue.shade400,
      _ => null,
    };
  }

  IconData _iconForAction(TvRemapAction action) {
    return switch (action) {
      TvRemapAction.channelUp => Icons.arrow_upward,
      TvRemapAction.channelDown => Icons.arrow_downward,
      TvRemapAction.toggleFavorite => Icons.favorite,
      TvRemapAction.togglePip => Icons.picture_in_picture_alt,
      TvRemapAction.openGuide => Icons.calendar_view_day,
      TvRemapAction.openQuickSearch => Icons.search,
      TvRemapAction.toggleMute => Icons.volume_off,
      TvRemapAction.showInfo => Icons.info_outline,
      TvRemapAction.toggleSubtitles => Icons.subtitles,
      TvRemapAction.cycleAspectRatio => Icons.aspect_ratio,
      TvRemapAction.openMultiView => Icons.dashboard_outlined,
      TvRemapAction.none => Icons.block,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final colorDot = _colorIndicatorFor(trigger.key);

    return TvFocusable(
      key: ValueKey('tv-remap-trigger-${trigger.identifier}'),
      onSelect: onSelect,
      semanticLabel: '${trigger.displayName}: ${action.displayName}',
      semanticButton: true,
      child: InkWell(
        onTap: onSelect,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: colorScheme.surfaceContainerHigh,
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              if (colorDot != null) ...[
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: colorDot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trigger.displayName,
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      trigger.isLongPress
                          ? 'Press and hold for 0.5s'
                          : 'Single short press',
                      style: TextStyle(
                        color: colorScheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    Icon(
                      _iconForAction(action),
                      size: 18,
                      color: colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        action.displayName,
                        style: TextStyle(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SystemReservedTile extends StatelessWidget {
  const _SystemReservedTile({
    required this.name,
    required this.role,
    required this.icon,
  });

  final String name;
  final String role;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        color: colorScheme.surfaceContainerLowest,
        border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colorScheme.outline),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    color: colorScheme.onSurface.withValues(alpha: 0.8),
                    fontWeight: FontWeight.w500,
                    fontSize: 14,
                  ),
                ),
                Text(
                  role,
                  style: TextStyle(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 12, color: colorScheme.outline),
                const SizedBox(width: 4),
                Text(
                  'Reserved',
                  style: TextStyle(
                    color: colorScheme.outline,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RemapActionSelectionDialog extends StatelessWidget {
  const _RemapActionSelectionDialog({
    required this.trigger,
    required this.currentAction,
  });

  final TvInputTrigger trigger;
  final TvRemapAction currentAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Dialog(
      backgroundColor: colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 600),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Assign Action to ${trigger.displayName}',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Select the action to perform when this remote key is pressed.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: TvRemapAction.values.length,
                  itemBuilder: (context, index) {
                    final action = TvRemapAction.values[index];
                    final isSelected = action == currentAction;

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: TvFocusable(
                        key: ValueKey('tv-remap-option-${action.name}'),
                        autofocus: isSelected,
                        onSelect: () => Navigator.of(context).pop(action),
                        semanticLabel: action.displayName,
                        semanticButton: true,
                        child: InkWell(
                          onTap: () => Navigator.of(context).pop(action),
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: isSelected
                                  ? colorScheme.primaryContainer.withValues(alpha: 0.4)
                                  : Colors.transparent,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_unchecked,
                                  size: 18,
                                  color: isSelected
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        action.displayName,
                                        style: TextStyle(
                                          color: colorScheme.onSurface,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        action.description,
                                        style: TextStyle(
                                          color: colorScheme.onSurfaceVariant,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TvFocusable(
                  onSelect: () => Navigator.of(context).pop(null),
                  semanticLabel: 'Cancel',
                  semanticButton: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colorScheme.outlineVariant),
                    ),
                    child: Text(
                      'Cancel',
                      style: TextStyle(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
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
