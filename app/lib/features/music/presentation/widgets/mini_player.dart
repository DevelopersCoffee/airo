import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../application/providers/music_provider.dart';
import 'now_playing_sheet.dart';

/// Compact player docked under Beats. Tapping it opens the full player.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(musicPlayerStateProvider).value;
    final track = state?.currentTrack;
    if (state == null || track == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final controller = ref.watch(musicControllerProvider);
    final total = state.duration.inMilliseconds;
    final hasError = state.errorMessage != null;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: AiroGlass(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: LinearProgressIndicator(
                minHeight: 2,
                value: total > 0
                    ? (state.position.inMilliseconds / total).clamp(0.0, 1.0)
                    : 0,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: 'Open player. ${track.title} by ${track.artist}',
                      excludeSemantics: true,
                      onTap: () => showNowPlayingSheet(context),
                      child: InkWell(
                        onTap: () => showNowPlayingSheet(context),
                        child: Row(
                          children: [
                            SizedBox.square(
                              dimension: 52,
                              child: AiroCoverArt(
                                title: track.title,
                                imageUrl: track.albumArt,
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  Text(
                                    hasError ? "Couldn't play" : track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: hasError
                                          ? colors.error
                                          : colors.onSurfaceVariant,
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
                  const SizedBox(width: 8),
                  BeatsPlayButton(state: state),
                  IconButton(
                    tooltip: 'Next song',
                    icon: const Icon(Icons.skip_next),
                    onPressed: state.hasNext ? controller.next : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
