import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/services/music_service.dart';

/// Shows the attribution that the listed tracks' licences require.
class TrackCredits extends StatelessWidget {
  const TrackCredits({super.key, required this.tracks});

  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final titlesByCredit = <TrackCredit, List<String>>{};
    for (final track in tracks) {
      final credit = track.credit;
      if (credit != null) {
        titlesByCredit.putIfAbsent(credit, () => []).add(track.title);
      }
    }
    if (titlesByCredit.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 24),
        Text('Credits', style: theme.textTheme.titleLarge),
        for (final MapEntry(key: credit, value: titles)
            in titlesByCredit.entries) ...[
          const SizedBox(height: 8),
          Text(
            '${titles.join(', ')} by ${credit.author}, '
            'licensed under ${credit.licenseName}.',
            style: theme.textTheme.bodySmall,
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => _open(credit.sourceUrl),
                child: Text(Uri.parse(credit.sourceUrl).host),
              ),
              TextButton(
                onPressed: () => _open(credit.licenseUrl),
                child: Text('${credit.licenseName} licence'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}
