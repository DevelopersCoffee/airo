import 'dart:math' as math;

import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/providers/music_provider.dart';
import '../../domain/services/music_service.dart';
import '../music_duration_format.dart';

/// Opens the full player over the current screen.
Future<void> showNowPlayingSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => const NowPlayingSheet(),
  );
}

/// The full player: a large cover, then the song, its progress and controls.
class NowPlayingSheet extends ConsumerWidget {
  const NowPlayingSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(musicPlayerStateProvider).value;
    final track = state?.currentTrack;
    if (state == null || track == null) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Text('Nothing is playing.', textAlign: TextAlign.center),
      );
    }

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = ref.watch(musicControllerProvider);
    final screen = MediaQuery.sizeOf(context);
    final coverSide = math.min(screen.width - 48, screen.height * 0.46);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: coverSide,
            child: AiroCoverArt(
              title: track.title,
              imageUrl: track.albumArt,
              borderRadius: BorderRadius.circular(20),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            track.title,
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            track.artist,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: colors.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          if (state.errorMessage != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                state.errorMessage!,
                style: TextStyle(color: colors.error),
                textAlign: TextAlign.center,
              ),
            )
          else
            _SeekBar(state: state, onSeek: controller.seek),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                iconSize: 32,
                tooltip: 'Previous song',
                icon: const Icon(Icons.skip_previous),
                onPressed: state.hasPrevious ? controller.previous : null,
              ),
              const SizedBox(width: 16),
              BeatsPlayButton(state: state, size: 36),
              const SizedBox(width: 16),
              IconButton(
                iconSize: 32,
                tooltip: 'Next song',
                icon: const Icon(Icons.skip_next),
                onPressed: state.hasNext ? controller.next : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Play, pause, retry or "loading", depending on what the player is doing.
class BeatsPlayButton extends ConsumerWidget {
  const BeatsPlayButton({super.key, required this.state, this.size = 24});

  final MusicPlayerState state;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(musicControllerProvider);
    if (state.isLoading) {
      return IconButton.filled(
        iconSize: size,
        tooltip: 'Loading song',
        onPressed: null,
        icon: SizedBox.square(
          dimension: size,
          child: const Padding(
            padding: EdgeInsets.all(3),
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    final (icon, tooltip, action) = switch (state) {
      MusicPlayerState(errorMessage: _?) => (
        Icons.refresh,
        'Try again',
        controller.resume,
      ),
      MusicPlayerState(isPlaying: true) => (
        Icons.pause,
        'Pause',
        controller.pause,
      ),
      _ => (Icons.play_arrow, 'Play', controller.resume),
    };
    final colors = Theme.of(context).colorScheme;
    return IconButton.filled(
      iconSize: size,
      tooltip: tooltip,
      // The app theme tints every icon button grey, which vanishes on the fill.
      style: IconButton.styleFrom(
        foregroundColor: colors.onPrimary,
        backgroundColor: colors.primary,
      ),
      icon: Icon(icon),
      onPressed: action,
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({required this.state, required this.onSeek});

  final MusicPlayerState state;
  final Future<void> Function(Duration position) onSeek;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  /// Where the thumb is being dragged, so playback does not pull it back.
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final total = widget.state.duration.inMilliseconds.toDouble();
    final position = widget.state.position.inMilliseconds.toDouble();
    final value = (_dragging ?? position).clamp(0.0, math.max(total, 0.0));
    final shown = Duration(milliseconds: value.round());
    final style = Theme.of(context).textTheme.bodySmall;

    return Column(
      children: [
        Slider(
          value: value.toDouble(),
          max: total > 0 ? total : 1,
          semanticFormatterCallback: (value) =>
              '${formatMusicTrackDuration(Duration(milliseconds: value.round()))}'
              ' of ${formatMusicTrackDuration(widget.state.duration)}',
          onChanged: total > 0
              ? (value) => setState(() => _dragging = value)
              : null,
          onChangeEnd: (value) async {
            await widget.onSeek(Duration(milliseconds: value.round()));
            if (mounted) setState(() => _dragging = null);
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(formatMusicTrackDuration(shown), style: style),
              Text(
                formatMusicTrackDuration(widget.state.duration),
                style: style,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
