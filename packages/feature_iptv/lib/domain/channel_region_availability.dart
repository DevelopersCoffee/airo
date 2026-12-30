import 'package:platform_channels/platform_channels.dart';

enum ChannelRegionAvailability { available, unknown, likelyBlocked }

ChannelRegionAvailability classifyChannelRegion(
  IPTVChannel channel,
  String? resolvedCountry,
) {
  if (channel.streamSources.any(
    (source) => source.health == ChannelSourceHealth.restricted,
  )) {
    return ChannelRegionAvailability.likelyBlocked;
  }
  final country = channel.country?.trim().toUpperCase();
  final region = resolvedCountry?.trim().toUpperCase();
  if (country == null || country.isEmpty || region == null || region.isEmpty) {
    return ChannelRegionAvailability.unknown;
  }
  if (country == region ||
      country == 'INT' ||
      country == 'WW' ||
      country == 'GLOBAL') {
    return ChannelRegionAvailability.available;
  }
  return ChannelRegionAvailability.likelyBlocked;
}

List<IPTVChannel> sortChannelsForRegion(
  Iterable<IPTVChannel> channels,
  String? resolvedCountry,
) {
  // One pass, keeping playlist order within each availability: a comparison
  // sort would classify every channel many times over.
  final byAvailability = [
    for (final _ in ChannelRegionAvailability.values) <IPTVChannel>[],
  ];
  for (final channel in channels) {
    byAvailability[classifyChannelRegion(channel, resolvedCountry).index].add(
      channel,
    );
  }
  return byAvailability.expand((group) => group).toList(growable: false);
}

IPTVChannel? firstRegionAvailableChannel(
  Iterable<IPTVChannel> channels,
  String? resolvedCountry,
) {
  for (final channel in channels) {
    if (classifyChannelRegion(channel, resolvedCountry) !=
        ChannelRegionAvailability.likelyBlocked) {
      return channel;
    }
  }
  return null;
}
