import 'package:feature_iptv/presentation/tv_ux/sections/playback_stats_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  testWidgets('shows decoded resolution as a height label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 48,
            child: PlaybackStatsBar(
              stats: AiroPlaybackStats(codec: 'h264', width: 1280, height: 720),
            ),
          ),
        ),
      ),
    );

    expect(find.text('720p'), findsOneWidget);
    expect(find.text('1280x720'), findsNothing);
  });

  testWidgets('shows advertised vs decoded mismatch notice', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 48,
            child: PlaybackStatsBar(
              stats: AiroPlaybackStats(codec: 'h264', width: 1280, height: 720),
              mismatchNotice: 'Labeled 4K, playing 720p',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Labeled 4K, playing 720p'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('airo-tv-quality-mismatch')),
      findsOneWidget,
    );
  });
}
