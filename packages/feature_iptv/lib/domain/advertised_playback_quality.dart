// Pure helpers for advertised channel quality vs actual decoded height.
//
// Advertised labels come from playlist metadata (`qualityUrls`) and channel
// name tokens ("4K", "UHD", "FHD", "1080p", "HD", "720p"). Decoded height
// comes from engine playback stats during playback. No progress or
// resolution is invented when those inputs are missing.

/// One advertised quality label with the minimum height it claims.
class AdvertisedQuality {
  const AdvertisedQuality({required this.label, required this.minHeight});

  /// User-facing token such as `4K`, `1080p`, or `HD`.
  final String label;

  /// Lowest decoded height that still matches this claim.
  final int minHeight;
}

/// Formats a decoded frame height for player chrome (`720p`, `4K`).
String? formatDecodedResolutionLabel(int? height) {
  if (height == null || height <= 0) return null;
  if (height >= 2160) return '4K';
  return '${height}p';
}

/// Best-effort advertised quality from playlist metadata and/or channel name.
AdvertisedQuality? parseAdvertisedQuality({
  String? name,
  Map<String, String>? qualityUrls,
  String? resolutionMetadata,
}) {
  final fromUrls = _fromQualityUrls(qualityUrls);
  if (fromUrls != null) return fromUrls;

  final fromResolution = _fromToken(resolutionMetadata);
  if (fromResolution != null) return fromResolution;

  return _fromToken(name);
}

/// When decoded height is clearly below the advertised claim, returns a short
/// notice such as `Labeled 4K, playing 720p`. Otherwise null.
String? qualityMismatchNotice({
  required AdvertisedQuality? advertised,
  required int? decodedHeight,
}) {
  if (advertised == null || decodedHeight == null || decodedHeight <= 0) {
    return null;
  }
  // "Clearly lower": at least one full quality tier below the claim
  // (e.g. 4K→1080, 1080→720), not a 1–2% encoder variance.
  final threshold = (advertised.minHeight * 0.75).floor();
  if (decodedHeight >= threshold) return null;

  final playing = formatDecodedResolutionLabel(decodedHeight);
  if (playing == null) return null;
  return 'Labeled ${advertised.label}, playing $playing';
}

AdvertisedQuality? _fromQualityUrls(Map<String, String>? qualityUrls) {
  if (qualityUrls == null || qualityUrls.isEmpty) return null;

  AdvertisedQuality? best;
  for (final key in qualityUrls.keys) {
    final parsed = _fromToken(key);
    if (parsed == null) continue;
    if (best == null || parsed.minHeight > best.minHeight) {
      best = parsed;
    }
  }
  return best;
}

AdvertisedQuality? _fromToken(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final upper = raw.toUpperCase();

  if (upper.contains('4K') || upper.contains('UHD') || upper.contains('2160')) {
    return const AdvertisedQuality(label: '4K', minHeight: 2160);
  }
  if (upper.contains('1080') || upper.contains('FHD')) {
    return const AdvertisedQuality(label: '1080p', minHeight: 1080);
  }
  if (upper.contains('720')) {
    return const AdvertisedQuality(label: '720p', minHeight: 720);
  }
  if (RegExp(r'(^|[\s\-_\[(])HD([\s\-_\])]|$)').hasMatch(upper) ||
      upper == 'HD') {
    return const AdvertisedQuality(label: 'HD', minHeight: 720);
  }
  if (upper.contains('480')) {
    return const AdvertisedQuality(label: '480p', minHeight: 480);
  }
  if (RegExp(r'(^|[\s\-_\[(])SD([\s\-_\])]|$)').hasMatch(upper) ||
      upper == 'SD') {
    return const AdvertisedQuality(label: 'SD', minHeight: 480);
  }
  return null;
}
