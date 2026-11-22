import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feature_iptv/presentation/tv_ux/sections/channel_number_entry_overlay.dart';
import 'package:platform_channels/platform_channels.dart';

void main() {
  const channel1 = IPTVChannel(
    id: 'ch-1',
    name: 'Channel One',
    streamUrl: 'https://stream.example/1',
    channelNumber: 101,
  );
  const channel2 = IPTVChannel(
    id: 'ch-2',
    name: 'Channel Two',
    streamUrl: 'https://stream.example/2',
    channelNumber: 102,
  );
  const channel3 = IPTVChannel(
    id: 'ch-3',
    name: 'Channel Three (Ordinal 3)',
    streamUrl: 'https://stream.example/3',
  );

  final channels = [channel1, channel2, channel3];

  testWidgets('accumulates digits and matches channel by channelNumber', (tester) async {
    final overlayKey = GlobalKey<ChannelNumberEntryOverlayState>();
    IPTVChannel? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ChannelNumberEntryOverlay(
                key: overlayKey,
                channels: channels,
                debounceDuration: const Duration(seconds: 10),
                onChannelSelected: (ch) => selected = ch,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('channel-number-entry-overlay')), findsNothing);

    // Enter 1, 0, 1
    overlayKey.currentState?.addDigit(1);
    await tester.pump();
    expect(find.byKey(const ValueKey('channel-number-entry-overlay')), findsOneWidget);
    expect(find.text('Ch 1'), findsOneWidget);

    overlayKey.currentState?.addDigit(0);
    await tester.pump();
    expect(find.text('Ch 10'), findsOneWidget);

    overlayKey.currentState?.addDigit(1);
    await tester.pump();
    expect(find.text('Ch 101'), findsOneWidget);
    expect(find.text('Channel One'), findsOneWidget);

    // Submit manually
    overlayKey.currentState?.submit();
    await tester.pump();

    expect(selected, channel1);
    expect(find.byKey(const ValueKey('channel-number-entry-overlay')), findsNothing);
  });

  testWidgets('falls back to 1-based channel index when explicit number is absent', (tester) async {
    final overlayKey = GlobalKey<ChannelNumberEntryOverlayState>();
    IPTVChannel? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ChannelNumberEntryOverlay(
                key: overlayKey,
                channels: channels,
                debounceDuration: const Duration(milliseconds: 300),
                onChannelSelected: (ch) => selected = ch,
              ),
            ],
          ),
        ),
      ),
    );

    // Channel 3 is ordinal index 3
    overlayKey.currentState?.addDigit(3);
    await tester.pump();
    expect(find.text('Channel Three (Ordinal 3)'), findsOneWidget);

    // Wait for auto-submit debounce
    await tester.pump(const Duration(milliseconds: 350));
    expect(selected, channel3);
  });

  testWidgets('shows not found feedback when no channel matches', (tester) async {
    final overlayKey = GlobalKey<ChannelNumberEntryOverlayState>();
    IPTVChannel? selected;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              ChannelNumberEntryOverlay(
                key: overlayKey,
                channels: channels,
                onChannelSelected: (ch) => selected = ch,
              ),
            ],
          ),
        ),
      ),
    );

    overlayKey.currentState?.addDigit(9);
    overlayKey.currentState?.addDigit(9);
    overlayKey.currentState?.addDigit(9);
    await tester.pump();

    overlayKey.currentState?.submit();
    await tester.pump();

    expect(find.text('Channel not found'), findsOneWidget);
    expect(selected, isNull);

    // Auto-dismisses after brief error duration
    await tester.pump(const Duration(milliseconds: 1300));
    expect(find.byKey(const ValueKey('channel-number-entry-overlay')), findsNothing);
  });
}
