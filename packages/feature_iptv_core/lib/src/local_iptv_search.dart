import 'package:core_workers/core_workers.dart';
import 'package:equatable/equatable.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_epg/platform_epg.dart';

import 'vod_series_grouping.dart';

/// CV-001 (#810, #1619): local, unified offline search across user-derived
/// IPTV channels, EPG program titles, VOD movies, and series.
/// Never queries a remote provider, YouTube, Plex, Jellyfin, or DLNA.

enum LocalIptvSearchResultType { channel, program, vod, series }

class LocalIptvSearchResult extends Equatable {
  const LocalIptvSearchResult({
    required this.type,
    required this.title,
    required this.channelId,
    required this.rank,
    this.subtitle,
    this.isFavorite = false,
    this.isRecent = false,
    this.streamUrl,
    this.providerName,
    this.posterUrl,
    this.vodItem,
    this.seriesGroup,
  });

  final LocalIptvSearchResultType type;
  final String title;
  final String? subtitle;
  final String channelId;

  /// Lower is better; used only for deterministic ordering in tests. Not a
  /// stable public score — sort order, not the number, is the contract.
  final int rank;

  final bool isFavorite;
  final bool isRecent;
  final String? streamUrl;
  final String? providerName;
  final String? posterUrl;
  final VodItem? vodItem;
  final VodSeriesGroup? seriesGroup;

  @override
  List<Object?> get props => [
    type,
    title,
    subtitle,
    channelId,
    rank,
    isFavorite,
    isRecent,
    streamUrl,
    providerName,
    posterUrl,
    vodItem,
    seriesGroup,
  ];
}

enum _MatchQuality { exact, prefix, substring }

/// Rebuildable local index over playlist channels, EPG program titles,
/// VOD movies, series, favorite channel ids, and recent channel ids (CV-006, #1619).
///
/// Query-time cost is O(entries); this targets typical BYOC playlist sizes
/// (thousands, not millions of channels) rather than an external indexer.
class LocalIptvSearchIndex {
  LocalIptvSearchIndex._(
    this._channels,
    this._programsByChannelId,
    this._favoriteChannelIds,
    this._recentRank,
    this._vodItems,
    this._seriesGroups,
    this._channelProviderNames,
  );

  factory LocalIptvSearchIndex.build({
    required List<IPTVChannel> channels,
    required Map<String, List<CompactEpgProgram>> programsByChannelId,
    required Set<String> favoriteChannelIds,
    required List<String> recentChannelIds,
    List<VodItem> vodItems = const [],
    List<VodSeriesGroup> seriesGroups = const [],
    Set<String> hiddenGroupIds = const {},
    Map<String, String> channelProviderNames = const {},
  }) {
    final recentRank = <String, int>{
      for (var i = 0; i < recentChannelIds.length; i++) recentChannelIds[i]: i,
    };
    // CV-021: hidden groups are excluded from the index entirely, not just
    // visually skipped, so they never surface as search results.
    final visibleChannels = hiddenGroupIds.isEmpty
        ? channels
        : channels
            .where((channel) => !hiddenGroupIds.contains(channel.group))
            .toList(growable: false);

    final visibleVod = hiddenGroupIds.isEmpty
        ? vodItems
        : vodItems
            .where((item) => !hiddenGroupIds.contains(item.group))
            .toList(growable: false);

    return LocalIptvSearchIndex._(
      List.unmodifiable(visibleChannels),
      Map.unmodifiable(programsByChannelId),
      Set.unmodifiable(favoriteChannelIds),
      Map.unmodifiable(recentRank),
      List.unmodifiable(visibleVod),
      List.unmodifiable(seriesGroups),
      Map.unmodifiable(channelProviderNames),
    );
  }

  final List<IPTVChannel> _channels;
  final Map<String, List<CompactEpgProgram>> _programsByChannelId;
  final Set<String> _favoriteChannelIds;
  final Map<String, int> _recentRank;
  final List<VodItem> _vodItems;
  final List<VodSeriesGroup> _seriesGroups;
  final Map<String, String> _channelProviderNames;

  int get totalEntries =>
      _channels.length +
      _vodItems.length +
      _seriesGroups.length +
      _programsByChannelId.values.fold<int>(0, (sum, list) => sum + list.length);

  /// Synchronous search over channels, guide programs, VOD items and series.
  List<LocalIptvSearchResult> search(String query) {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const [];

    final results = <_ScoredResult>[];

    // 1. Live channels
    for (final channel in _channels) {
      final nameQuality = _matchQuality(channel.name, normalized);
      final groupQuality = _matchQuality(channel.group, normalized);
      final aliasQuality = channel.altNames.fold<_MatchQuality?>(
        null,
        (best, alias) => _better(best, _matchQuality(alias, normalized)),
      );
      final quality = _better(_better(nameQuality, groupQuality), aliasQuality);
      if (quality == null) continue;

      final providerName = _channelProviderNames[channel.id] ??
          (channel.sources.isNotEmpty ? channel.sources.first : null);

      results.add(
        _ScoredResult(
          LocalIptvSearchResult(
            type: LocalIptvSearchResultType.channel,
            title: channel.name,
            subtitle: channel.group,
            channelId: channel.id,
            rank: 0,
            isFavorite: _favoriteChannelIds.contains(channel.id),
            isRecent: _recentRank.containsKey(channel.id),
            streamUrl: channel.streamUrl,
            providerName: providerName,
            posterUrl: channel.logoUrl,
          ),
          quality,
          _recentRank[channel.id],
        ),
      );
    }

    // 2. Guide EPG programs
    _programsByChannelId.forEach((channelId, programs) {
      final channel = _channels.where((c) => c.id == channelId).firstOrNull;
      final providerName = _channelProviderNames[channelId] ??
          (channel != null && channel.sources.isNotEmpty ? channel.sources.first : null);

      for (final program in programs) {
        final titleQuality = _matchQuality(program.title, normalized);
        final subtitleQuality = program.subtitle != null
            ? _matchQuality(program.subtitle!, normalized)
            : null;
        final quality = _better(titleQuality, subtitleQuality);
        if (quality == null) continue;

        results.add(
          _ScoredResult(
            LocalIptvSearchResult(
              type: LocalIptvSearchResultType.program,
              title: program.title,
              subtitle: program.subtitle ?? channel?.name,
              channelId: channelId,
              rank: 0,
              isFavorite: _favoriteChannelIds.contains(channelId),
              isRecent: _recentRank.containsKey(channelId),
              streamUrl: channel?.streamUrl,
              providerName: providerName,
              posterUrl: channel?.logoUrl,
            ),
            quality,
            _recentRank[channelId],
          ),
        );
      }
    });

    // 3. VOD items (movies & standalone episodes)
    for (final item in _vodItems) {
      final titleQuality = _matchQuality(item.title, normalized);
      final groupQuality = _matchQuality(item.group, normalized);
      final quality = _better(titleQuality, groupQuality);
      if (quality == null) continue;

      final providerName = _channelProviderNames[item.id];

      results.add(
        _ScoredResult(
          LocalIptvSearchResult(
            type: LocalIptvSearchResultType.vod,
            title: item.title,
            subtitle: item.group,
            channelId: item.id,
            rank: 0,
            isFavorite: _favoriteChannelIds.contains(item.id),
            isRecent: _recentRank.containsKey(item.id),
            streamUrl: item.streamUrl,
            providerName: providerName,
            posterUrl: item.posterUrl,
            vodItem: item,
          ),
          quality,
          _recentRank[item.id],
        ),
      );
    }

    // 4. VOD Series groups
    for (final group in _seriesGroups) {
      final titleQuality = _matchQuality(group.seriesTitle, normalized);
      if (titleQuality == null) continue;

      final firstEp = group.episodes.firstOrNull;
      final providerName = firstEp != null ? _channelProviderNames[firstEp.id] : null;

      results.add(
        _ScoredResult(
          LocalIptvSearchResult(
            type: LocalIptvSearchResultType.series,
            title: group.seriesTitle,
            subtitle: '${group.episodes.length} episodes',
            channelId: group.seriesId,
            rank: 0,
            isFavorite: _favoriteChannelIds.contains(group.seriesId),
            isRecent: _recentRank.containsKey(group.seriesId),
            streamUrl: firstEp?.streamUrl,
            providerName: providerName,
            posterUrl: firstEp?.posterUrl,
            seriesGroup: group,
          ),
          titleQuality,
          _recentRank[group.seriesId],
        ),
      );
    }

    results.sort(_compare);

    return [
      for (var i = 0; i < results.length; i++) _withRank(results[i].result, i),
    ];
  }

  /// Asynchronously searches the index, executing off the main UI isolate via
  /// [runOffMain] when the catalog size exceeds [offMainThreshold] (AC #1619).
  Future<List<LocalIptvSearchResult>> searchAsync(
    String query, {
    int offMainThreshold = 200,
  }) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return const [];

    if (totalEntries < offMainThreshold) {
      return search(query);
    }

    return runOffMain(
      () => search(query),
      debugName: 'LocalIptvSearch.searchAsync',
    );
  }

  LocalIptvSearchResult _withRank(LocalIptvSearchResult result, int rank) {
    return LocalIptvSearchResult(
      type: result.type,
      title: result.title,
      subtitle: result.subtitle,
      channelId: result.channelId,
      rank: rank,
      isFavorite: result.isFavorite,
      isRecent: result.isRecent,
      streamUrl: result.streamUrl,
      providerName: result.providerName,
      posterUrl: result.posterUrl,
      vodItem: result.vodItem,
      seriesGroup: result.seriesGroup,
    );
  }

  int _compare(_ScoredResult a, _ScoredResult b) {
    final qualityCompare = a.quality.index.compareTo(b.quality.index);
    if (qualityCompare != 0) return qualityCompare;

    final favoriteCompare = _boolRank(
      b.result.isFavorite,
    ).compareTo(_boolRank(a.result.isFavorite));
    if (favoriteCompare != 0) return favoriteCompare;

    final aRecent = a.recentRank;
    final bRecent = b.recentRank;
    if (aRecent != null || bRecent != null) {
      if (aRecent == null) return 1;
      if (bRecent == null) return -1;
      final recentCompare = aRecent.compareTo(bRecent);
      if (recentCompare != 0) return recentCompare;
    }

    final typeCompare = a.result.type.index.compareTo(b.result.type.index);
    if (typeCompare != 0) return typeCompare;

    return a.result.title.compareTo(b.result.title);
  }

  int _boolRank(bool value) => value ? 1 : 0;

  _MatchQuality? _matchQuality(String haystack, String normalizedQuery) {
    final normalizedHaystack = haystack.trim().toLowerCase();
    if (normalizedHaystack == normalizedQuery) return _MatchQuality.exact;
    if (normalizedHaystack.startsWith(normalizedQuery)) {
      return _MatchQuality.prefix;
    }
    if (normalizedHaystack.contains(normalizedQuery)) {
      return _MatchQuality.substring;
    }
    return null;
  }

  _MatchQuality? _better(_MatchQuality? a, _MatchQuality? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.index <= b.index ? a : b;
  }
}

class _ScoredResult {
  const _ScoredResult(this.result, this.quality, this.recentRank);

  final LocalIptvSearchResult result;
  final _MatchQuality quality;
  final int? recentRank;
}
