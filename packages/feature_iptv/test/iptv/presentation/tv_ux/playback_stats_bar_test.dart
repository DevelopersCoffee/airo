import 'package:feature_iptv/presentation/tv_ux/sections/playback_stats_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  testWidgets('renders exact available playback facts', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 48,
            child: PlaybackStatsBar(
              stats: AiroPlaybackStats(
                codec: 'h264',
                width: 1920,
                height: 1080,
                bitrateKbps: 5000,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('H264'), findsOneWidget);
    expect(find.text('1920x1080'), findsOneWidget);
    expect(find.text('5000 kbps'), findsOneWidget);
  });

  testWidgets('omits facts the engine did not report', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 48,
            child: PlaybackStatsBar(stats: AiroPlaybackStats(codec: 'av1')),
          ),
        ),
      ),
    );

    expect(find.text('AV1'), findsOneWidget);
    expect(find.textContaining('kbps'), findsNothing);
    expect(find.textContaining('x'), findsNothing);
  });

  Future<void> pumpBar(WidgetTester tester, AiroPlaybackStats stats) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(height: 48, child: PlaybackStatsBar(stats: stats)),
        ),
      ),
    );
  }

  testWidgets('shows buffer ahead, frame rate and dropped frames', (
    tester,
  ) async {
    await pumpBar(
      tester,
      const AiroPlaybackStats(
        cacheDuration: Duration(seconds: 12, milliseconds: 400),
        framesPerSecond: 25,
        droppedFrames: 3,
      ),
    );

    expect(find.text('12.4 s'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('airo-tv-playback-stall-hint')),
      findsNothing,
    );
  });

  testWidgets('a low buffer explains source vs network, including the VPN '
      'check', (tester) async {
    await pumpBar(
      tester,
      const AiroPlaybackStats(cacheDuration: Duration(milliseconds: 800)),
    );

    expect(
      find.byKey(const ValueKey('airo-tv-playback-stall-hint')),
      findsOneWidget,
    );
    expect(
      find.textContaining('the source is the likely cause'),
      findsOneWidget,
    );
    expect(find.textContaining('VPN off, then on'), findsOneWidget);
  });

  testWidgets('a suggested source switch also shows the hint', (tester) async {
    await pumpBar(
      tester,
      const AiroPlaybackStats(codec: 'h264', failoverSuggested: true),
    );

    expect(
      find.byKey(const ValueKey('airo-tv-playback-stall-hint')),
      findsOneWidget,
    );
  });

  test('formatBufferSeconds', () {
    expect(formatBufferSeconds(Duration.zero), '0.0 s');
    expect(formatBufferSeconds(const Duration(milliseconds: 2450)), '2.5 s');
    expect(formatBufferSeconds(const Duration(seconds: 95)), '95 s');
  });
}
