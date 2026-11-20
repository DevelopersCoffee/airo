import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/providers/parental_pin_providers.dart';
import '../../widgets/tv_pin_entry_dialog.dart';

/// TV Settings section for Parental Controls and PIN protection (#1625).
class TvParentalPinSection extends ConsumerWidget {
  const TvParentalPinSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(parentalPinCoordinatorProvider);
    final notifier = ref.read(parentalPinCoordinatorProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 8),
      children: [
        // Status Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colorScheme.outlineVariant.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    state.isPinSet ? Icons.lock : Icons.lock_open,
                    color: state.isPinSet ? colorScheme.primary : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    state.isPinSet ? 'Parental PIN Active' : 'Parental PIN Not Set',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                state.isPinSet
                    ? 'Age-restricted channels and protected settings require your PIN.'
                    : 'Set a 4-digit PIN to lock sensitive channels or protect settings.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (!state.isPinSet)
                    TvFocusable(
                      key: const ValueKey('tv-parental-set-pin-button'),
                      semanticLabel: 'Set Parental PIN',
                      autofocus: true,
                      onSelect: () => TvPinEntryDialog.show(
                        context,
                        title: 'Set 4-Digit Parental PIN',
                        subtitle: 'Remember this PIN to unlock channels and settings.',
                        isSettingPin: true,
                      ),
                      child: FilledButton.icon(
                        icon: const Icon(Icons.add),
                        label: const Text('Set PIN'),
                        onPressed: () => TvPinEntryDialog.show(
                          context,
                          title: 'Set 4-Digit Parental PIN',
                          subtitle: 'Remember this PIN to unlock channels and settings.',
                          isSettingPin: true,
                        ),
                      ),
                    )
                  else ...[
                    TvFocusable(
                      key: const ValueKey('tv-parental-change-pin-button'),
                      semanticLabel: 'Change Parental PIN',
                      onSelect: () => _handleChangePin(context, notifier),
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Change PIN'),
                        onPressed: () => _handleChangePin(context, notifier),
                      ),
                    ),
                    const SizedBox(width: 12),
                    TvFocusable(
                      key: const ValueKey('tv-parental-clear-pin-button'),
                      semanticLabel: 'Disable Parental PIN',
                      onSelect: () => _handleClearPin(context, notifier),
                      child: TextButton.icon(
                        icon: const Icon(Icons.delete_outline),
                        label: const Text('Disable PIN'),
                        onPressed: () => _handleClearPin(context, notifier),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),

        // Settings Lock Toggle
        TvFocusable(
          key: const ValueKey('tv-parental-settings-lock-tile'),
          semanticLabel: state.isSettingsLocked
              ? 'Lock Settings and Sources, On'
              : 'Lock Settings and Sources, Off',
          onSelect: () {
            if (!state.isPinSet) {
              TvPinEntryDialog.show(
                context,
                title: 'Set PIN First',
                subtitle: 'A PIN is required to lock settings.',
                isSettingPin: true,
              );
            } else {
              notifier.setSettingsLockEnabled(!state.isSettingsLocked);
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: colorScheme.outlineVariant.withValues(alpha: 0.3),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.admin_panel_settings_outlined,
                  color: state.isSettingsLocked
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Lock Settings & Sources',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Requires PIN before altering settings or playlist sources (survives restart).',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: state.isSettingsLocked,
                  onChanged: (val) {
                    if (!state.isPinSet) {
                      TvPinEntryDialog.show(context, isSettingPin: true);
                    } else {
                      notifier.setSettingsLockEnabled(val);
                    }
                  },
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),

        // Locked Channels Count Summary
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.tv_off_outlined, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Locked Channels',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${state.lockedChannelIds.length} channels explicitly locked. Use channel menu to toggle.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (state.lockedChannelIds.isNotEmpty)
                TvFocusable(
                  key: const ValueKey('tv-parental-unlock-all-button'),
                  semanticLabel: 'Unlock all channels',
                  onSelect: () => _handleUnlockAll(context, notifier),
                  child: TextButton(
                    onPressed: () => _handleUnlockAll(context, notifier),
                    child: const Text('Unlock All'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _handleChangePin(
    BuildContext context,
    ParentalPinNotifier notifier,
  ) async {
    final verified = await TvPinEntryDialog.show(
      context,
      title: 'Enter Current PIN',
      subtitle: 'Verify your current PIN before changing it.',
    );
    if (!verified || !context.mounted) return;

    await TvPinEntryDialog.show(
      context,
      title: 'Enter New 4-Digit PIN',
      isSettingPin: true,
    );
  }

  Future<void> _handleClearPin(
    BuildContext context,
    ParentalPinNotifier notifier,
  ) async {
    final verified = await TvPinEntryDialog.show(
      context,
      title: 'Enter PIN to Disable',
      subtitle: 'This will remove PIN protection across all channels and settings.',
    );
    if (verified) {
      await notifier.clearPin();
    }
  }

  Future<void> _handleUnlockAll(
    BuildContext context,
    ParentalPinNotifier notifier,
  ) async {
    final verified = await TvPinEntryDialog.show(
      context,
      title: 'Enter PIN to Unlock All Channels',
    );
    if (verified) {
      await notifier.unlockAllChannels();
    }
  }
}
