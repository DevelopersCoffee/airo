import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import '../../../application/providers/channel_filters_provider.dart';
import '../../../application/providers/iptv_providers.dart';
import '../../widgets/channel_initials.dart';
import 'tv_continue_watching_scaffold.dart';

/// Continue Watching horizontal rail for live IPTV channels (10-foot / D-pad).
class TvContinueWatchingLiveRail extends ConsumerStatefulWidget {
  const TvContinueWatchingLiveRail({
    super.key,
    required this.channels,
    required this.onPlayChannel,
    this.autofocusFirst = false,
    this.showRemoveHint = true,
    this.showResumeBadge = true,
    this.onFocusChannel,
  });

  final List<IPTVChannel> channels;
  final ValueChanged<IPTVChannel> onPlayChannel;
  final bool autofocusFirst;

  /// When false, the long-press toast is suppressed (e.g. Home immersive
  /// header already carries the hold-OK copy).
  final bool showRemoveHint;

  /// Shows a RESUME pill on each thumbnail.
  final bool showResumeBadge;

  final ValueChanged<IPTVChannel>? onFocusChannel;

  @override
  ConsumerState<TvContinueWatchingLiveRail> createState() =>
      _TvContinueWatchingLiveRailState();
}

class _TvContinueWatchingLiveRailState
    extends ConsumerState<TvContinueWatchingLiveRail> {
  var _showRemoveHint = false;

  static const _focusBleed = 12.0;
  static const _railEndInset = 24.0;

  @override
  Widget build(BuildContext context) {
    if (widget.channels.isEmpty) return const SizedBox.shrink();

    final colors = Theme.of(context).colorScheme;
    var assignedAutofocus = false;

    return TvContinueWatchingScaffold(
      showRemoveHint: widget.showRemoveHint && _showRemoveHint,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AiroSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(
                bottom: AiroSpacing.md,
                left: _focusBleed,
              ),
              child: Text(
                'Continue Watching',
                style: AiroTypography.titleLarge.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
            SizedBox(
              height:
                  MediaCard.railHeightFor(MediaCardVariant.continueWatching) +
                  _focusBleed,
              child: ListView.separated(
                clipBehavior: Clip.none,
                padding: const EdgeInsets.only(
                  left: _focusBleed,
                  right: _railEndInset,
                  top: _focusBleed / 2,
                ),
                scrollDirection: Axis.horizontal,
                itemCount: widget.channels.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AiroSpacing.md),
                itemBuilder: (context, index) {
                  final channel = widget.channels[index];
                  final autofocus = widget.autofocusFirst && !assignedAutofocus;
                  if (autofocus) assignedAutofocus = true;
                  return MediaCard(
                    key: ValueKey('cw-${channel.id}'),
                    name: channel.name,
                    subtitle: categoryDisplayLabel(channel.group),
                    logoUrl: channel.logoUrl,
                    initials: channelInitials(channel.name),
                    variant: MediaCardVariant.continueWatching,
                    showResumeBadge: widget.showResumeBadge,
                    isLive: false,
                    autofocus: autofocus,
                    selectLongPressForSecondary: true,
                    onTap: () => widget.onPlayChannel(channel),
                    onLongPress: () => _remove(channel.id),
                    onFocus: () {
                      widget.onFocusChannel?.call(channel);
                      if (widget.showRemoveHint) {
                        setState(() => _showRemoveHint = true);
                      }
                    },
                    onUnfocus: () {
                      if (!mounted || !widget.showRemoveHint) return;
                      setState(() => _showRemoveHint = false);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _remove(String channelId) async {
    await ref.read(removeFromRecentlyWatchedProvider(channelId).future);
    if (!mounted) return;
    setState(() => _showRemoveHint = false);
  }
}
