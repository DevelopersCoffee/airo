import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/parental_pin_providers.dart';

/// TV and 10-foot accessible PIN entry dialog with a D-pad friendly numpad.
class TvPinEntryDialog extends ConsumerStatefulWidget {
  const TvPinEntryDialog({
    super.key,
    this.title = 'Enter Parental PIN',
    this.subtitle,
    this.isSettingPin = false,
    this.onSuccess,
  });

  final String title;
  final String? subtitle;
  final bool isSettingPin;
  final VoidCallback? onSuccess;

  static Future<bool> show(
    BuildContext context, {
    String title = 'Enter Parental PIN',
    String? subtitle,
    bool isSettingPin = false,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => TvPinEntryDialog(
        title: title,
        subtitle: subtitle,
        isSettingPin: isSettingPin,
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<TvPinEntryDialog> createState() => _TvPinEntryDialogState();
}

class _TvPinEntryDialogState extends ConsumerState<TvPinEntryDialog> {
  String _currentPin = '';
  String? _errorMessage;
  bool _isSubmitting = false;

  void _onDigitPressed(String digit) {
    if (_isSubmitting || _currentPin.length >= 4) return;
    setState(() {
      _currentPin += digit;
      _errorMessage = null;
    });
    if (_currentPin.length == 4) {
      _submitPin();
    }
  }

  void _onBackspace() {
    if (_isSubmitting || _currentPin.isEmpty) return;
    setState(() {
      _currentPin = _currentPin.substring(0, _currentPin.length - 1);
      _errorMessage = null;
    });
  }

  Future<void> _submitPin() async {
    if (_currentPin.length != 4) return;
    setState(() => _isSubmitting = true);

    final notifier = ref.read(parentalPinCoordinatorProvider.notifier);

    if (widget.isSettingPin) {
      await notifier.setPin(_currentPin);
      if (!mounted) return;
      widget.onSuccess?.call();
      Navigator.of(context).pop(true);
      return;
    }

    final success = await notifier.verifyPin(_currentPin);
    if (!mounted) return;

    if (success) {
      widget.onSuccess?.call();
      Navigator.of(context).pop(true);
    } else {
      final state = ref.read(parentalPinCoordinatorProvider);
      setState(() {
        _isSubmitting = false;
        _currentPin = '';
        _errorMessage = state.isLockedOut
            ? 'Too many attempts. Locked for 30s.'
            : 'Incorrect PIN (${5 - state.failedAttempts} attempts left)';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(parentalPinCoordinatorProvider);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: TvOverscanConstants.horizontalInset,
        vertical: TvOverscanConstants.verticalInset,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock_outline,
                size: 36,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                widget.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center,
              ),
              if (widget.subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  widget.subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 16),
              // 4 PIN Dots
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (index) {
                  final isFilled = index < _currentPin.length;
                  return Container(
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isFilled
                          ? theme.colorScheme.primary
                          : theme.colorScheme.surfaceContainerHighest,
                      border: Border.all(
                        color: theme.colorScheme.outline.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                    ),
                  );
                }),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  key: const ValueKey('tv-pin-error-text'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 20),
              // Numpad 3x4 grid
              if (!state.isLockedOut)
                _buildNumpad(theme)
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Text(
                    'Locked out for security.\nPlease wait before trying again.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              const SizedBox(height: 16),
              TvFocusable(
                key: const ValueKey('tv-pin-cancel-button'),
                semanticLabel: 'Cancel',
                onSelect: () => Navigator.of(context).pop(false),
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNumpad(ThemeData theme) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var row = 0; row < 3; row++) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var col = 1; col <= 3; col++) ...[
                _numpadButton('${row * 3 + col}', theme),
                if (col < 3) const SizedBox(width: 12),
              ],
            ],
          ),
          const SizedBox(height: 8),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _actionButton(
              key: const ValueKey('tv-pin-backspace'),
              icon: Icons.backspace_outlined,
              label: 'Delete',
              theme: theme,
              onPressed: _onBackspace,
            ),
            const SizedBox(width: 12),
            _numpadButton('0', theme),
            const SizedBox(width: 12),
            _actionButton(
              key: const ValueKey('tv-pin-clear'),
              icon: Icons.clear,
              label: 'Clear',
              theme: theme,
              onPressed: () => setState(() {
                _currentPin = '';
                _errorMessage = null;
              }),
            ),
          ],
        ),
      ],
    );
  }

  Widget _numpadButton(String digit, ThemeData theme) {
    return TvFocusable(
      key: ValueKey('tv-pin-key-$digit'),
      semanticLabel: digit,
      onSelect: () => _onDigitPressed(digit),
      child: InkWell(
        onTap: () => _onDigitPressed(digit),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 56,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            digit,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionButton({
    required Key key,
    required IconData icon,
    required String label,
    required ThemeData theme,
    required VoidCallback onPressed,
  }) {
    return TvFocusable(
      key: key,
      semanticLabel: label,
      onSelect: onPressed,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 56,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          child: Icon(icon, size: 20, color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
