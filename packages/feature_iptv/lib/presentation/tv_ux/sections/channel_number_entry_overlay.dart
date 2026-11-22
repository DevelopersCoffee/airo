import 'dart:async';

import 'package:flutter/material.dart';
import 'package:platform_channels/platform_channels.dart';

/// Overlay that appears when typing numeric digits (0-9) on remote or keyboard.
/// Displays accumulated channel digits and auto-tunes after a timeout or on select.
class ChannelNumberEntryOverlay extends StatefulWidget {
  const ChannelNumberEntryOverlay({
    super.key,
    required this.channels,
    required this.onChannelSelected,
    this.debounceDuration = const Duration(milliseconds: 1500),
  });

  final List<IPTVChannel> channels;
  final ValueChanged<IPTVChannel> onChannelSelected;
  final Duration debounceDuration;

  @override
  State<ChannelNumberEntryOverlay> createState() =>
      ChannelNumberEntryOverlayState();
}

class ChannelNumberEntryOverlayState
    extends State<ChannelNumberEntryOverlay> {
  String _digits = '';
  Timer? _submitTimer;
  bool _notFound = false;

  bool get isActive => _digits.isNotEmpty || _notFound;
  String get currentDigits => _digits;

  IPTVChannel? get matchedChannel {
    if (_digits.isEmpty) return null;
    final target = int.tryParse(_digits);
    if (target == null) return null;

    // First try explicit channelNumber / tvg-chno
    for (final ch in widget.channels) {
      if (ch.channelNumber == target) return ch;
    }

    // Fall back to 1-based list index
    if (target >= 1 && target <= widget.channels.length) {
      return widget.channels[target - 1];
    }

    return null;
  }

  void addDigit(int digit) {
    if (digit < 0 || digit > 9) return;
    _submitTimer?.cancel();
    setState(() {
      _notFound = false;
      if (_digits.length >= 5) {
        // Limit to 5 digits to prevent unbounded growth
        _digits = '$digit';
      } else {
        _digits = '$_digits$digit';
      }
    });

    _submitTimer = Timer(widget.debounceDuration, submit);
  }

  void submit() {
    _submitTimer?.cancel();
    _submitTimer = null;
    final match = matchedChannel;

    if (match != null) {
      widget.onChannelSelected(match);
      dismiss();
    } else if (_digits.isNotEmpty) {
      setState(() {
        _notFound = true;
      });
      _submitTimer = Timer(const Duration(milliseconds: 1200), dismiss);
    }
  }

  void dismiss() {
    _submitTimer?.cancel();
    _submitTimer = null;
    if (mounted) {
      setState(() {
        _digits = '';
        _notFound = false;
      });
    }
  }

  @override
  void dispose() {
    _submitTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isActive) return const SizedBox.shrink();

    final match = matchedChannel;
    final theme = Theme.of(context);

    return Positioned(
      key: const ValueKey('channel-number-entry-overlay'),
      top: 32,
      right: 32,
      child: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        color: const Color(0xE6101524),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _notFound
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Ch $_digits',
                key: const ValueKey('channel-number-digits-text'),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
              const SizedBox(height: 4),
              if (_notFound)
                Text(
                  'Channel not found',
                  key: const ValueKey('channel-number-not-found-text'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                )
              else if (match != null)
                Text(
                  match.name,
                  key: const ValueKey('channel-number-match-name'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white70,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
