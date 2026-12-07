import 'package:flutter/material.dart';
import 'package:platform_player/platform_player.dart';

import '../../../domain/advertised_playback_quality.dart';

/// Live playback facts for the TV shell's STATS row.
///
/// Shows only what the engine actually reports (#2162): codec, decoded
/// resolution, bitrate, buffer ahead, frame rate and dropped frames. When the
/// buffer runs low, or the engine suggests switching source, a hint helps the
/// viewer tell a source problem from a network one before blaming the player.
/// An optional host-computed notice (#2161) can also flag advertised-vs-decoded
/// quality mismatch.
class PlaybackStatsBar extends StatelessWidget {
  const PlaybackStatsBar({super.key, required this.stats, this.mismatchNotice});

  final AiroPlaybackStats stats;

  /// Optional advertised-vs-decoded notice already computed by the host.
  final String? mismatchNotice;

  /// Below this much buffered media a stall is imminent or under way.
  static const lowBufferThreshold = Duration(seconds: 3);

  bool get _showStallHint {
    final buffer = stats.cacheDuration;
    return stats.failoverSuggested ||
        (buffer != null && buffer < lowBufferThreshold);
  }

  @override
  Widget build(BuildContext context) {
    final decodedLabel = formatDecodedResolutionLabel(stats.height);
    final facts = <Widget>[
      if (_showStallHint) const _StallHint(),
      if (stats.cacheDuration case final buffer?)
        _PlaybackFact(
          key: const ValueKey('airo-tv-playback-stats-buffer'),
          label: 'Buffer',
          value: formatBufferSeconds(buffer),
          warn: buffer < lowBufferThreshold,
        ),
      if (stats.codec case final codec?)
        _PlaybackFact(label: 'Codec', value: codec.toUpperCase()),
      if (decodedLabel != null)
        _PlaybackFact(label: 'Resolution', value: decodedLabel)
      else if (stats.resolution case final resolution?)
        _PlaybackFact(label: 'Resolution', value: resolution),
      if (stats.bitrateKbps case final bitrate?)
        _PlaybackFact(label: 'Bitrate', value: '$bitrate kbps'),
      if (stats.framesPerSecond case final fps?)
        _PlaybackFact(
          label: 'FPS',
          value: fps.toStringAsFixed(fps < 10 ? 1 : 0),
        ),
      if (stats.droppedFrames case final dropped?)
        _PlaybackFact(label: 'Dropped', value: '$dropped'),
      if (mismatchNotice != null && mismatchNotice!.isNotEmpty)
        _PlaybackFact(
          key: const ValueKey('airo-tv-quality-mismatch'),
          label: 'Quality',
          value: mismatchNotice!,
        ),
    ];

    return Semantics(
      label: 'Live playback statistics',
      child: ListView.separated(
        key: const ValueKey('airo-tv-playback-stats'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        itemCount: facts.length,
        separatorBuilder: (_, _) => const VerticalDivider(width: 24),
        itemBuilder: (_, index) => facts[index],
      ),
    );
  }
}

/// "12.4 s" under a minute, whole seconds above.
String formatBufferSeconds(Duration buffer) {
  final seconds = buffer.inMilliseconds / 1000;
  return seconds < 60
      ? '${seconds.toStringAsFixed(1)} s'
      : '${seconds.round()} s';
}

class _StallHint extends StatelessWidget {
  const _StallHint();

  static const message =
      'Low buffer. If only this channel stalls, the source is the likely '
      'cause. If every channel stalls, check your network and retry with '
      'your VPN off, then on.';

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.tertiary;
    return Row(
      key: const ValueKey('airo-tv-playback-stall-hint'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.network_check, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          message,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
        ),
      ],
    );
  }
}

class _PlaybackFact extends StatelessWidget {
  const _PlaybackFact({
    super.key,
    required this.label,
    required this.value,
    this.warn = false,
  });

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: theme.textTheme.labelSmall?.copyWith(color: Colors.white54),
        ),
        Text(
          value,
          style: warn
              ? theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.tertiary,
                )
              : theme.textTheme.labelLarge,
        ),
      ],
    );
  }
}
