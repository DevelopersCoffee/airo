import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import '../../application/providers/iptv_providers.dart';
import '../../application/providers/local_iptv_search_providers.dart';
import '../../domain/local_iptv_search.dart';

/// TV-safe local search results panel (CV-006, #1619): grouped channel,
/// program, and VOD results for [localIptvSearchQueryProvider], focus-safe and
/// overflow-safe at TV viewport sizes.
class LocalSearchResultsPanel extends ConsumerWidget {
  const LocalSearchResultsPanel({super.key, this.onChannelSelected});

  /// Called after a channel or VOD result is selected and playback has started.
  /// The search overlay is modal (a [Dialog.fullscreen]); without this,
  /// selecting a channel left the dialog open with nothing re-claiming
  /// D-pad focus, so the remote appeared dead until Back was pressed.
  final VoidCallback? onChannelSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(localIptvSearchQueryProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (query.trim().isEmpty) {
      return Center(
        child: Text(
          'Search your channels and guide',
          style: theme.textTheme.bodyLarge?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    final resultsAsync = ref.watch(localIptvSearchResultsProvider);

    return resultsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => const Center(child: Text('Search failed. Try again.')),
      data: (results) {
        if (results.isEmpty) {
          return Center(
            child: Text(
              'No results for "$query"',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }

        final channelResults = results
            .where((r) => r.type == LocalIptvSearchResultType.channel)
            .toList(growable: false);
        final programResults = results
            .where((r) => r.type == LocalIptvSearchResultType.program)
            .toList(growable: false);
        final vodResults = results
            .where(
              (r) =>
                  r.type == LocalIptvSearchResultType.vod ||
                  r.type == LocalIptvSearchResultType.series,
            )
            .toList(growable: false);

        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          children: [
            if (channelResults.isNotEmpty) ...[
              const _SectionHeader('Channels'),
              const SizedBox(height: 8),
              for (var i = 0; i < channelResults.length; i++)
                _ResultRow(
                  result: channelResults[i],
                  autofocus: i == 0,
                  onChannelSelected: onChannelSelected,
                ),
              const SizedBox(height: 20),
            ],
            if (programResults.isNotEmpty) ...[
              const _SectionHeader('Guide'),
              const SizedBox(height: 8),
              for (var i = 0; i < programResults.length; i++)
                _ResultRow(
                  result: programResults[i],
                  autofocus: channelResults.isEmpty && i == 0,
                  onChannelSelected: onChannelSelected,
                ),
              const SizedBox(height: 20),
            ],
            if (vodResults.isNotEmpty) ...[
              const _SectionHeader('Movies & Shows'),
              const SizedBox(height: 8),
              for (var i = 0; i < vodResults.length; i++)
                _ResultRow(
                  result: vodResults[i],
                  autofocus:
                      channelResults.isEmpty &&
                      programResults.isEmpty &&
                      i == 0,
                  onChannelSelected: onChannelSelected,
                ),
            ],
          ],
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
      ),
    );
  }
}

class _ResultRow extends ConsumerWidget {
  const _ResultRow({
    required this.result,
    this.autofocus = false,
    this.onChannelSelected,
  });

  final LocalIptvSearchResult result;
  final bool autofocus;
  final VoidCallback? onChannelSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    final (icon, hintText) = switch (result.type) {
      LocalIptvSearchResultType.channel => (
        Icons.tv_rounded,
        'Press OK to play this channel',
      ),
      LocalIptvSearchResultType.program => (
        Icons.live_tv_rounded,
        'Guide result for ${result.subtitle ?? result.title}',
      ),
      LocalIptvSearchResultType.vod => (
        Icons.movie_outlined,
        'Press OK to play this movie',
      ),
      LocalIptvSearchResultType.series => (
        Icons.video_library_outlined,
        'Press OK to play this series',
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TvFocusable(
        autofocus: autofocus,
        onSelect: () {
          final channels = ref.read(iptvChannelsProvider).value ?? const [];

          if (result.type == LocalIptvSearchResultType.channel ||
              result.type == LocalIptvSearchResultType.program) {
            for (final channel in channels) {
              if (channel.id == result.channelId) {
                ref.read(iptvStreamingServiceProvider).playChannel(channel);
                onChannelSelected?.call();
                return;
              }
            }
          } else if (result.type == LocalIptvSearchResultType.vod) {
            final vod = result.vodItem;
            if (vod != null) {
              final syntheticChannel = IPTVChannel(
                id: vod.id,
                name: vod.title,
                streamUrl: vod.streamUrl,
                logoUrl: vod.posterUrl,
                group: vod.group,
                category: ChannelCategory.movies,
              );
              ref.read(iptvStreamingServiceProvider).playChannel(syntheticChannel);
              onChannelSelected?.call();
              return;
            }
          } else if (result.type == LocalIptvSearchResultType.series) {
            final firstEp = result.seriesGroup?.episodes.firstOrNull;
            if (firstEp != null) {
              final syntheticChannel = IPTVChannel(
                id: firstEp.id,
                name: '${result.seriesGroup!.seriesTitle} - ${firstEp.title}',
                streamUrl: firstEp.streamUrl,
                logoUrl: firstEp.posterUrl,
                group: firstEp.group,
                category: ChannelCategory.movies,
              );
              ref.read(iptvStreamingServiceProvider).playChannel(syntheticChannel);
              onChannelSelected?.call();
              return;
            }
          }
        },
        semanticLabel: result.title,
        semanticHint: hintText,
        semanticButton: true,
        borderRadius: 10,
        child: InkWell(
          onTap: () {
            final channels = ref.read(iptvChannelsProvider).value ?? const [];
            if (result.type == LocalIptvSearchResultType.channel ||
                result.type == LocalIptvSearchResultType.program) {
              for (final channel in channels) {
                if (channel.id == result.channelId) {
                  ref.read(iptvStreamingServiceProvider).playChannel(channel);
                  onChannelSelected?.call();
                  return;
                }
              }
            } else if (result.type == LocalIptvSearchResultType.vod) {
              final vod = result.vodItem;
              if (vod != null) {
                final syntheticChannel = IPTVChannel(
                  id: vod.id,
                  name: vod.title,
                  streamUrl: vod.streamUrl,
                  logoUrl: vod.posterUrl,
                  group: vod.group,
                  category: ChannelCategory.movies,
                );
                ref.read(iptvStreamingServiceProvider).playChannel(syntheticChannel);
                onChannelSelected?.call();
                return;
              }
            } else if (result.type == LocalIptvSearchResultType.series) {
              final firstEp = result.seriesGroup?.episodes.firstOrNull;
              if (firstEp != null) {
                final syntheticChannel = IPTVChannel(
                  id: firstEp.id,
                  name: '${result.seriesGroup!.seriesTitle} - ${firstEp.title}',
                  streamUrl: firstEp.streamUrl,
                  logoUrl: firstEp.posterUrl,
                  group: firstEp.group,
                  category: ChannelCategory.movies,
                );
                ref.read(iptvStreamingServiceProvider).playChannel(syntheticChannel);
                onChannelSelected?.call();
                return;
              }
            }
          },
          borderRadius: BorderRadius.circular(10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colorScheme.surface,
              border: Border.all(color: colorScheme.outlineVariant),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 20,
                    color: colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          result.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                        if (result.subtitle != null || result.providerName != null) ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              if (result.subtitle != null)
                                Flexible(
                                  child: Text(
                                    result.subtitle!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                        ),
                                  ),
                                ),
                              if (result.subtitle != null && result.providerName != null)
                                Text(
                                  ' • ',
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.copyWith(
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                ),
                              if (result.providerName != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    result.providerName!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.labelSmall
                                        ?.copyWith(
                                          color: colorScheme.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (result.isFavorite)
                    Icon(Icons.favorite, size: 16, color: colorScheme.error),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
