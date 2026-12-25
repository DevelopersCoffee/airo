import 'package:platform_channels/platform_channels.dart';

import 'providers/channel_filters_provider.dart';
import 'providers/home_category_rails_provider.dart';

const channelSearchLimit = 60;

/// Channels matching every word of [query], best first: the name starts with
/// it, a word in the name does, the name contains it, then category or country
/// matches. The viewer's own country leads within each, and geo-blocked
/// channels come last.
List<IPTVChannel> searchChannels({
  required Iterable<IPTVChannel> channels,
  required String query,
  Set<String> hiddenGroupIds = const {},
  String? regionCountry,
}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return const [];
  final words = needle.split(RegExp(r'\s+'));
  final region = regionCountry?.trim().toUpperCase();
  // Many channels share few groups and countries.
  final details = <(String, String?), String>{};
  final tiers = List.generate(9, (_) => <IPTVChannel>[]);

  for (final channel in channels) {
    if (hiddenGroupIds.contains(channel.group)) continue;
    final name = channel.name.toLowerCase();
    final int rank;
    if (name.startsWith(needle)) {
      rank = 0;
    } else if (name.contains(' $needle')) {
      rank = 1;
    } else if (words.every(name.contains)) {
      rank = 2;
    } else {
      final about = details.putIfAbsent(
        (channel.group, channel.country),
        () => '${channel.group} ${countryDisplayLabel(channel.country)}'
            .toLowerCase(),
      );
      if (!words.every((w) => name.contains(w) || about.contains(w))) continue;
      rank = 3;
    }
    final local =
        region != null && channel.country?.trim().toUpperCase() == region;
    tiers[isGeoBlockedChannel(channel) ? 8 : rank * 2 + (local ? 0 : 1)].add(
      channel,
    );
  }
  return tiers
      .expand((tier) => tier)
      .take(channelSearchLimit)
      .toList(growable: false);
}
