import 'package:flutter/foundation.dart';

/// A single version's release notes entry for the in-app changelog (#1624).
@immutable
class ChangelogEntry {
  const ChangelogEntry({
    required this.version,
    required this.releaseDate,
    required this.title,
    required this.highlights,
  });

  final String version;
  final String releaseDate;
  final String title;
  final List<String> highlights;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ChangelogEntry &&
          runtimeType == other.runtimeType &&
          version == other.version;

  @override
  int get hashCode => version.hashCode;
}

/// Authoritative release history sourced from `docs/release/` release pipeline (#1624).
const List<ChangelogEntry> defaultAiroTvChangelog = [
  ChangelogEntry(
    version: '0.0.6',
    releaseDate: 'September 2026',
    title: 'Aika Stream v0.0.6 — Spatial Audio & Engine Tuning',
    highlights: [
      'Spatial Mode audio virtualization with room scale & head tracking presets.',
      'CoreML Apple Silicon acceleration companion artifact support for speech recognition.',
      'Bounded channel-health warmup avoiding dead streams during TV surfing.',
      'Improved D-pad leanback focus indicators and TV settings navigation.',
    ],
  ),
  ChangelogEntry(
    version: '0.0.5',
    releaseDate: 'August 2026',
    title: 'Aika Stream v0.0.5 — Browse Controls & UI Consolidation',
    highlights: [
      'Aika Stream consolidation: streamlined IPTV surface without bundled media.',
      'TV Explorer browse controls: search, category, country, and language filters.',
      'First-run country selection with settings path to change country anytime.',
      'Unified player overlay layer across portrait, landscape, and fullscreen modes.',
    ],
  ),
  ChangelogEntry(
    version: '0.0.4',
    releaseDate: 'August 2026',
    title: 'Aika Stream v0.0.4 — MultiView & Background Sync',
    highlights: [
      'MultiView v1: watch multiple live streams simultaneously on supported devices.',
      'Background EPG refresh keeping programming schedule up to date.',
      'Thermal and memory budget compliance for extended leanback viewing.',
    ],
  ),
  ChangelogEntry(
    version: '0.0.2',
    releaseDate: 'July 2026',
    title: 'Aika Stream v0.0.2 — Native Rust Parser Integration',
    highlights: [
      'High-throughput Rust M3U parser running completely off the main isolate.',
      'Fire TV Stick 4K and Google TV performance hardening.',
      'Zero dropped frames during 10,000+ channel playlist loading.',
    ],
  ),
  ChangelogEntry(
    version: '0.0.1',
    releaseDate: 'June 2026',
    title: 'Aika Stream v0.0.1 — Initial Release',
    highlights: [
      'Initial release of Aika Stream IPTV player for Android TV, Fire TV, and mobile.',
      'Live stream playback with hardware decoding acceleration.',
      'XMLTV EPG integration and favorite channel bookmarks.',
    ],
  ),
];

/// The most recent release entry in [defaultAiroTvChangelog].
ChangelogEntry? get latestAiroTvChangelogEntry =>
    defaultAiroTvChangelog.isNotEmpty ? defaultAiroTvChangelog.first : null;

