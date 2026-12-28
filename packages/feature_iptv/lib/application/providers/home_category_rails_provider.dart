import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import 'channel_filters_provider.dart';
import 'iptv_providers.dart';

/// One browsable row on TV Home.
class HomeChannelRail {
  const HomeChannelRail({
    required this.title,
    required this.channels,
    required this.totalCount,
    this.category,
    this.country,
    this.favoritesOnly = false,
  });

  final String title;

  /// At most [homeRailChannelLimit] channels.
  final List<IPTVChannel> channels;
  final int totalCount;

  /// Guide filters that show this row in full. None set means every channel.
  final String? category;
  final String? country;
  final bool favoritesOnly;
}

const homeRailChannelLimit = 12;

/// Smaller groups do not earn a row; the Guide still lists them.
const _minRailChannels = 3;
const _maxCategoryRails = 20;
const _maxCountryRails = 3;

/// Familiar genres first, in a fixed order so a row never moves between
/// visits. Everything else follows by size.
const _leadingCategories = [
  'news',
  'movies',
  'entertainment',
  'sports',
  'music',
  'kids',
  'series',
  'documentary',
  'comedy',
  'lifestyle',
];

/// Labels playlists use for "no category".
const _uncategorized = {
  '',
  'general',
  'undefined',
  'uncategorized',
  'unknown',
  'other',
};

bool isUncategorizedKey(String key) => _uncategorized.contains(key);

bool isGeoBlockedChannel(IPTVChannel channel) =>
    channel.name.toLowerCase().contains('[geo-blocked]');

/// Familiar genres first, then the largest categories.
int compareCategoryKeys(String a, String b, int Function(String key) count) {
  int rank(String key) {
    final index = _leadingCategories.indexOf(key);
    return index < 0 ? _leadingCategories.length : index;
  }

  final byRank = rank(a).compareTo(rank(b));
  if (byRank != 0) return byRank;
  final bySize = count(b).compareTo(count(a));
  return bySize != 0 ? bySize : a.compareTo(b);
}

/// Category and country rows for TV Home, grouped in one pass because a
/// playlist can hold many thousands of channels.
List<HomeChannelRail> buildHomeCategoryRails({
  required Iterable<IPTVChannel> channels,
  Set<String> hiddenGroupIds = const {},
  String? regionCountry,
}) {
  final categories = <String, _RailBucket>{};
  final countries = <String, _RailBucket>{};
  final region = regionCountry?.trim().toUpperCase();
  // Few distinct groups, many channels: split each group label once.
  final labelsByGroup = <String, List<String>>{};

  for (final channel in channels) {
    if (hiddenGroupIds.contains(channel.group)) continue;
    final labels = labelsByGroup.putIfAbsent(
      channel.group,
      () => channelCategoryLabels(channel.group),
    );
    for (final label in labels) {
      final key = categoryFilterKey(label);
      if (isUncategorizedKey(key)) continue;
      categories
          .putIfAbsent(key, () => _RailBucket(label, region))
          .add(channel);
    }
    final country = channel.country?.trim().toUpperCase() ?? '';
    if (country.isNotEmpty) {
      countries
          .putIfAbsent(country, () => _RailBucket(country, region))
          .add(channel);
    }
  }

  final categoryKeys =
      categories.keys
          .where((key) => categories[key]!.count >= _minRailChannels)
          .toList()
        ..sort(
          (a, b) => compareCategoryKeys(a, b, (key) => categories[key]!.count),
        );

  // One country only would repeat the whole library.
  final countryKeys = countries.length < 2
      ? <String>[]
      : (countries.keys
            .where((key) => countries[key]!.count >= _minRailChannels)
            .toList()
          ..sort((a, b) {
            if (a == region) return -1;
            if (b == region) return 1;
            final bySize = countries[b]!.count.compareTo(countries[a]!.count);
            return bySize != 0 ? bySize : a.compareTo(b);
          }));

  final categoryRails = [
    for (final key in categoryKeys.take(_maxCategoryRails))
      HomeChannelRail(
        title: categoryTitle(categories[key]!.label),
        channels: categories[key]!.picks,
        totalCount: categories[key]!.count,
        category: categories[key]!.label,
      ),
  ];
  final countryRails = [
    for (final key in countryKeys.take(_maxCountryRails))
      HomeChannelRail(
        title: 'From ${_countryName(key)}',
        channels: countries[key]!.picks,
        totalCount: countries[key]!.count,
        country: key,
      ),
  ];
  // The viewer's own country leads; the others are for exploring at the end.
  final leadsWithRegion = countryKeys.isNotEmpty && countryKeys.first == region;
  return [
    if (leadsWithRegion) countryRails.first,
    ...categoryRails,
    ...countryRails.skip(leadsWithRegion ? 1 : 0),
  ];
}

/// Up to [homeRailChannelLimit] channels: those with a logo first and
/// geo-blocked ones last. Playlist order otherwise.
List<IPTVChannel> pickHomeRailChannels(Iterable<IPTVChannel> channels) {
  final bucket = _RailBucket('', null);
  channels.forEach(bucket.add);
  return bucket.picks;
}

final homeCategoryRailsProvider = Provider<List<HomeChannelRail>>((ref) {
  return buildHomeCategoryRails(
    channels: ref.watch(iptvChannelsProvider).value ?? const [],
    hiddenGroupIds: ref.watch(hiddenGroupIdsProvider).value ?? const {},
    regionCountry: ref.watch(regionResolutionProvider).value?.countryCode,
  );
});

class _RailBucket {
  _RailBucket(this.label, this.region);

  final String label;
  final String? region;
  var count = 0;

  /// Channels by [_tier], best first.
  final _tiers = List.generate(5, (_) => <IPTVChannel>[], growable: false);

  void add(IPTVChannel channel) {
    count++;
    final target = _tiers[_tier(channel)];
    if (target.length < homeRailChannelLimit) target.add(channel);
  }

  int _tier(IPTVChannel channel) {
    if (isGeoBlockedChannel(channel)) return 4;
    final local =
        region != null && channel.country?.trim().toUpperCase() == region;
    final hasLogo = channel.logoUrl?.isNotEmpty ?? false;
    return (local ? 0 : 2) + (hasLogo ? 0 : 1);
  }

  List<IPTVChannel> get picks => _tiers
      .expand((tier) => tier)
      .take(homeRailChannelLimit)
      .toList(growable: false);
}

String categoryTitle(String label) =>
    label.isEmpty ? label : label[0].toUpperCase() + label.substring(1);

String _countryName(String code) {
  // The display label is "<flag> <name>"; a row title reads better without
  // the flag, which many TV fonts cannot draw.
  final label = countryDisplayLabel(code);
  final space = label.indexOf(' ');
  return space < 0 ? label : label.substring(space + 1);
}
