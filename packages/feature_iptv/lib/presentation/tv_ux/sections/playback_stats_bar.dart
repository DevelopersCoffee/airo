import 'package:flutter/material.dart';
import 'package:platform_player/platform_player.dart';

import '../../../domain/advertised_playback_quality.dart';

class PlaybackStatsBar extends StatelessWidget {
  const PlaybackStatsBar({super.key, required this.stats, this.mismatchNotice});

  final AiroPlaybackStats stats;

  /// Optional advertised-vs-decoded notice already computed by the host.
  final String? mismatchNotice;

  @override
  Widget build(BuildContext context) {
    final decodedLabel = formatDecodedResolutionLabel(stats.height);
    final facts = <Widget>[
      if (stats.codec case final codec?)
        _PlaybackFact(label: 'Codec', value: codec.toUpperCase()),
      if (decodedLabel != null)
        _PlaybackFact(label: 'Resolution', value: decodedLabel)
      else if (stats.resolution case final resolution?)
        _PlaybackFact(label: 'Resolution', value: resolution),
      if (stats.bitrateKbps case final bitrate?)
        _PlaybackFact(label: 'Bitrate', value: '$bitrate kbps'),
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

class _PlaybackFact extends StatelessWidget {
  const _PlaybackFact({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: Theme.of(
            context,
          ).textTheme.labelSmall?.copyWith(color: Colors.white54),
        ),
        Text(value, style: Theme.of(context).textTheme.labelLarge),
      ],
    );
  }
}
