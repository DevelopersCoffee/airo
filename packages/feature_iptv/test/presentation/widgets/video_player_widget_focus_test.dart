import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('hiding the controls leaves the search keyboard open', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          streamingStateProvider.overrideWith(
            (ref) => Stream.value(
              StreamingState(
                playbackState: PlaybackState.playing,
                isLiveStream: true,
                currentChannel: const IPTVChannel(
                  id: 'news-1',
                  name: 'City News Live',
                  streamUrl: 'https://example.com/news.m3u8',
                  group: 'News',
                ),
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: VideoPlayerWidget())),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    showModalBottomSheet<void>(
      context: tester.element(find.byType(VideoPlayerWidget)),
      builder: (_) => const TextField(autofocus: true),
    );
    // Bounded pumps: the player keeps frames scheduled.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    expect(field.widget.focusNode.hasFocus, isTrue);

    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(field.widget.focusNode.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
  });
}
