import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_channels/platform_channels.dart';

import 'channel_filters_provider.dart';
import 'home_category_rails_provider.dart';
import 'iptv_providers.dart';

/// One tab of the player's quick-browse overlay.
class QuickBrowseSection {
  const QuickBrowseSection({required this.label, required this.channels});

  final String label;
  final List<IPTVChannel> channels;
}

const similarChannelLimit = 30;

/// Every category's channels, grouped once per library so opening the overlay
/// over a playing channel stays instant with many thousands of channels.
final quickBrowseCategoriesProvider = Provider<List<QuickBrowseSection>>((ref) {
  return buildQuickBrowseCategories(
    channels: ref.watch(iptvChannelsProvider).value ?? const [],
    hiddenGroupIds: ref.watch(hiddenGroupIdsProvider).value ?? const {},
    regionCountry: ref.watch(regionResolutionProvider).value?.countryCode,
  );
});

/// Categories in the order Home shows them. Within one, the viewer's own
/// country comes first and geo-blocked channels last.
List<QuickBrowseSection> buildQuickBrowseCategories({
  required Iterable<IPTVChannel> channels,
  Set<String> hiddenGroupIds = const {},
  String? regionCountry,
}) {
  final region = regionCountry?.trim().toUpperCase();
  final labelsByGroup = <String, List<String>>{};
  final names = <String, String>{};
  final local = <String, List<IPTVChannel>>{};
  final foreign = <String, List<IPTVChannel>>{};
  final blocked = <String, List<IPTVChannel>>{};

  for (final channel in channels) {
    if (hiddenGroupIds.contains(channel.group)) continue;
    final labels = labelsByGroup.putIfAbsent(
      channel.group,
      () => channelCategoryLabels(channel.group),
    );
    final tier = isGeoBlockedChannel(channel)
        ? blocked
        : region != null && channel.country?.trim().toUpperCase() == region
        ? local
        : foreign;
    for (final label in labels) {
      final key = categoryFilterKey(label);
      if (isUncategorizedKey(key)) continue;
      names.putIfAbsent(key, () => label);
      tier.putIfAbsent(key, () => []).add(channel);
    }
  }

  int count(String key) =>
      (local[key]?.length ?? 0) +
      (foreign[key]?.length ?? 0) +
      (blocked[key]?.length ?? 0);
  final keys = names.keys.toList()
    ..sort((a, b) => compareCategoryKeys(a, b, count));
  return [
    for (final key in keys)
      QuickBrowseSection(
        label: categoryTitle(names[key]!),
        channels: [...?local[key], ...?foreign[key], ...?blocked[key]],
      ),
  ];
}

/// Channels that share a category with [current], best match first: same
/// country and language, then either, then the rest of the category.
List<IPTVChannel> similarChannels({
  required IPTVChannel current,
  required List<QuickBrowseSection> categories,
}) {
  final keys = channelCategoryLabels(current.group).map(categoryFilterKey);
  final country = current.country?.trim().toUpperCase();
  final languages = current.languages.toSet();
  final tiers = List.generate(3, (_) => <IPTVChannel>[]);
  final seen = {current.id};
  for (final section in categories) {
    if (!keys.contains(categoryFilterKey(section.label))) continue;
    for (final channel in section.channels) {
      if (isGeoBlockedChannel(channel) || !seen.add(channel.id)) continue;
      final sameCountry =
          country != null && channel.country?.trim().toUpperCase() == country;
      final sameLanguage = channel.languages.any(languages.contains);
      tiers[2 - (sameCountry ? 1 : 0) - (sameLanguage ? 1 : 0)].add(channel);
    }
  }
  return tiers
      .expand((tier) => tier)
      .take(similarChannelLimit)
      .toList(growable: false);
}
