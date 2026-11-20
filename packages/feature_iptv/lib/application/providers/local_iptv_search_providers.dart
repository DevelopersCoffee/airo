import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:platform_epg/platform_epg.dart';

import '../../domain/local_iptv_search.dart';
import '../content_source_store.dart';
import 'guide_providers.dart';
import 'iptv_providers.dart';
import 'vod_providers.dart';

/// Combines channels, EPG program titles, VOD movies, series, favorites, and recents into a
/// searchable, unified [LocalIptvSearchIndex] across all configured providers (#810, #1619).
///
/// EPG coverage uses the currently-loaded paged guide window, not the full
/// XMLTV timetable. If no guide page has loaded yet, search falls back to
/// channels, VOD, favorites, and recents only.
final localIptvSearchIndexProvider = FutureProvider<LocalIptvSearchIndex>((
  ref,
) async {
  final epgWindow = ref.read(
    guidePagedWindowProvider.select((state) => state.window),
  );
  final channels = await ref.watch(iptvChannelsProvider.future);
  final favoriteIds = await ref.watch(favoriteChannelIdsProvider.future);
  final recentChannels = await ref.watch(
    recentlyWatchedChannelsProvider.future,
  );
  final hiddenGroupIds = await ref.watch(hiddenGroupIdsProvider.future);
  final vodItems = ref.watch(vodItemsProvider);
  final seriesGroups = ref.watch(vodSeriesGroupsProvider);

  List<ContentSourceConfig> configuredSources = const [];
  try {
    configuredSources = await ref.watch(configuredContentSourcesProvider.future);
  } catch (_) {
    // If sources fail or are unconfigured, fallback gracefully
  }

  final channelProviderNames = <String, String>{
    for (final source in configuredSources) source.id: source.label,
  };

  final programsByChannelId = <String, List<CompactEpgProgram>>{
    for (final entry in epgWindow?.entries ?? const <CompactEpgWindowEntry>[])
      entry.channelId: entry.programs,
  };

  return LocalIptvSearchIndex.build(
    channels: channels,
    programsByChannelId: programsByChannelId,
    favoriteChannelIds: favoriteIds.toSet(),
    recentChannelIds: [for (final channel in recentChannels) channel.id],
    vodItems: vodItems,
    seriesGroups: seriesGroups,
    hiddenGroupIds: hiddenGroupIds,
    channelProviderNames: channelProviderNames,
  );
}, retry: surfaceChannelFailureInsteadOfRetrying);

/// The search screen's query text. Independent of [channelSearchQueryProvider]
/// (the Live TV grid's quick-filter) -- opening search must not perturb the
/// grid, matching [guideSearchQueryProvider]'s existing independence pattern.
final localIptvSearchQueryProvider = StateProvider<String>((ref) => '');

/// Ranked results for the current [localIptvSearchQueryProvider] value.
/// Executes search off the main UI isolate via `runOffMain` when catalog size is large (#1619).
final localIptvSearchResultsProvider =
    FutureProvider<List<LocalIptvSearchResult>>((ref) async {
      final query = ref.watch(localIptvSearchQueryProvider);
      if (query.trim().isEmpty) return const [];

      final index = await ref.watch(localIptvSearchIndexProvider.future);
      return index.searchAsync(query);
    });
