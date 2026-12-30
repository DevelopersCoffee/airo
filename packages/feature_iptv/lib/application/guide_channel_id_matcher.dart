import 'package:platform_epg/platform_epg.dart';

/// Finds the guide's own channel id for a playlist channel id.
///
/// Playlists and guides name the same channel differently: iptv-org writes
/// `ZeeTeluguNews.in@SD`, EPGShare01 writes `Zee.Telugu.News.in`. Matching
/// goes from strict to loose and stops at the first level that answers:
///
/// 1. the same id, ignoring case and the playlist's `@feed` suffix;
/// 2. the same letters and digits, with the same country;
/// 3. level 2 without a trailing HD/SD marker, preferring the playlist's own
///    quality when the guide lists both.
///
/// A level with several equally good answers gives none: a missing guide row
/// is better than another channel's programmes.
class GuideChannelIdMatcher {
  GuideChannelIdMatcher(Iterable<String> guideIds) {
    for (final id in guideIds.toSet()) {
      _exact.putIfAbsent(id.toLowerCase(), () => id);
      final key = _ChannelKey.parse(id);
      if (key == null) continue;
      _byName.putIfAbsent(key.full, () => []).add(id);
      _byBaseName.putIfAbsent(key.base, () => []).add((id, key.quality));
    }
  }

  final Map<String, String> _exact = {};
  final Map<String, List<String>> _byName = {};
  final Map<String, List<(String, _Quality?)>> _byBaseName = {};

  /// The guide is asked about the whole playlist for every page of hours.
  final Map<String, String?> _resolved = {};

  /// The guide id for [playlistId], or null when the guide has no clear match.
  String? resolve(String playlistId) =>
      _resolved.putIfAbsent(playlistId, () => _resolve(playlistId));

  String? _resolve(String playlistId) {
    final exact =
        _exact[playlistId.toLowerCase()] ??
        _exact[_withoutFeed(playlistId).toLowerCase()];
    if (exact != null) return exact;

    final key = _ChannelKey.parse(playlistId);
    if (key == null) return null;
    final sameName = _byName[key.full];
    if (sameName != null) return sameName.length == 1 ? sameName.single : null;

    final sameBase = _byBaseName[key.base];
    if (sameBase == null) return null;
    if (sameBase.length == 1) return sameBase.single.$1;
    final wanted = key.quality ?? _Quality.standard;
    final sameQuality = [
      for (final (id, quality) in sameBase)
        if ((quality ?? _Quality.standard) == wanted) id,
    ];
    return sameQuality.length == 1 ? sameQuality.single : null;
  }
}

/// Answers playlist channel ids from a guide that uses its own ids.
class ChannelMatchedEpgRepository implements CompactEpgRepository {
  ChannelMatchedEpgRepository({
    required this.guide,
    required Iterable<String> guideIds,
  }) : _matcher = GuideChannelIdMatcher(guideIds);

  final CompactEpgRepository guide;
  final GuideChannelIdMatcher _matcher;

  Map<String, List<String>> _requestedByGuideId(Iterable<String> channelIds) {
    final requested = <String, List<String>>{};
    for (final channelId in channelIds) {
      final guideId = _matcher.resolve(channelId);
      if (guideId == null) continue;
      requested.putIfAbsent(guideId, () => []).add(channelId);
    }
    return requested;
  }

  @override
  Future<CompactEpgSlice> loadCurrentNext({
    required Iterable<String> channelIds,
    required DateTime now,
  }) async {
    final requested = _requestedByGuideId(channelIds);
    final slice = await guide.loadCurrentNext(
      channelIds: requested.keys,
      now: now,
    );
    return CompactEpgSlice(
      entries: [
        for (final entry in slice.entries)
          for (final channelId in requested[entry.channelId] ?? const [])
            CompactEpgEntry(
              channelId: channelId,
              channelName: entry.channelName,
              channelNumber: entry.channelNumber,
              current: entry.current,
              next: entry.next,
              sourceRef: entry.sourceRef,
            ),
      ],
      generatedAt: slice.generatedAt,
      expiresAt: slice.expiresAt,
      source: slice.source,
    );
  }

  @override
  Future<CompactEpgWindow> loadWindow(GuideWindowQuery query) async {
    final requested = _requestedByGuideId(query.channelIds);
    final window = await guide.loadWindow(
      GuideWindowQuery(
        channelIds: requested.keys,
        windowStart: query.windowStart,
        windowEnd: query.windowEnd,
        now: query.now,
      ),
    );
    return CompactEpgWindow(
      entries: [
        for (final entry in window.entries)
          for (final channelId in requested[entry.channelId] ?? const [])
            CompactEpgWindowEntry(
              channelId: channelId,
              channelName: entry.channelName,
              channelNumber: entry.channelNumber,
              programs: entry.programs,
              gaps: entry.gaps,
              sourceRef: entry.sourceRef,
            ),
      ],
      windowStart: window.windowStart,
      windowEnd: window.windowEnd,
      generatedAt: window.generatedAt,
      expiresAt: window.expiresAt,
      source: window.source,
      schemaVersion: window.schemaVersion,
    );
  }
}

enum _Quality { standard, high }

String _withoutFeed(String id) {
  final at = id.lastIndexOf('@');
  return at > 0 ? id.substring(0, at) : id;
}

class _ChannelKey {
  const _ChannelKey({
    required this.full,
    required this.base,
    required this.quality,
  });

  /// Null when [id] has no letters to compare, such as a bare number.
  static _ChannelKey? parse(String id) {
    final lower = id.trim().toLowerCase();
    var name = _withoutFeed(lower);
    final feed = lower.substring(name.length);
    var country = '';
    final dot = name.length - 3;
    if (dot > 0 &&
        name[dot] == '.' &&
        _isLetter(name.codeUnitAt(dot + 1)) &&
        _isLetter(name.codeUnitAt(dot + 2))) {
      country = name.substring(dot + 1);
      name = name.substring(0, dot);
    }

    final kept = StringBuffer();
    var hasLetter = false;
    for (final unit in name.codeUnits) {
      final isLetter = _isLetter(unit) || unit > 0x7f;
      hasLetter |= isLetter;
      // `+` tells Discovery+ from Discovery.
      if (isLetter || _isDigit(unit) || unit == 0x2b) kept.writeCharCode(unit);
    }
    if (!hasLetter) return null;

    final full = kept.toString();
    var base = full;
    var quality = _feedQuality(feed);
    for (final (marker, markerQuality) in _markers) {
      if (full.length > marker.length && full.endsWith(marker)) {
        base = full.substring(0, full.length - marker.length);
        quality = markerQuality;
        break;
      }
    }
    return _ChannelKey(
      full: '$full|$country',
      base: '$base|$country',
      quality: quality,
    );
  }

  final String full;
  final String base;
  final _Quality? quality;

  static const _markers = [
    ('uhd', _Quality.high),
    ('fhd', _Quality.high),
    ('4k', _Quality.high),
    ('hd', _Quality.high),
    ('sd', _Quality.standard),
  ];

  static _Quality? _feedQuality(String feed) {
    if (feed.contains('hd') || feed.contains('4k')) return _Quality.high;
    return feed == '@sd' ? _Quality.standard : null;
  }

  static bool _isLetter(int unit) => unit >= 0x61 && unit <= 0x7a;
  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;
}
