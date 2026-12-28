import 'dart:async';

import 'package:feature_iptv/presentation/widgets/tv_mini_guide_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feature_iptv/feature_iptv.dart';

// Mirrors iptv_screen_default_to_live_test.dart's setup: overrides the
// channel/recent/streaming providers directly so the screen builds without
// touching real SharedPreferences or a real playback engine.
final _channels = [
  const IPTVChannel(
    id: 'c1',
    name: 'Channel One',
    streamUrl: 'https://example.com/c1.m3u8',
    group: 'News',
    category: ChannelCategory.news,
  ),
];

/// Answers every availability probe with a partial-content success.
///
/// Without this the shell's background channel scan issues real HTTP, which
/// `TestWidgetsFlutterBinding` fails with status 400 — every channel then
/// becomes `StreamAvailability.unavailable` and `_selectChannel` refuses to
/// play it. Whether that landed before or after a tap used to depend purely
/// on how many frames `pumpAndSettle` happened to pump, which made these
/// tests quietly timing-dependent.
class _FakeProbeTransport implements StreamProbeTransport {
  @override
  Future<StreamProbeHttpResponse> get(
    StreamProbeRequest request, {
    required StreamProbeCancellation cancellation,
  }) async {
    return const StreamProbeHttpResponse(statusCode: 206);
  }
}

class _RecordingStreamingService extends VideoPlayerStreamingService {
  _RecordingStreamingService({required this.played})
    : super(engine: FakeAiroPlaybackEngine());

  final List<IPTVChannel> played;
  int stopCount = 0;
  final calls = <String>[];
  bool playing = false;

  @override
  StreamingState get currentState => playing
      ? StreamingState(
          playbackState: PlaybackState.playing,
          currentChannel: _channels.single,
          isLiveStream: true,
        )
      : super.currentState;

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> resume() async => calls.add('resume');

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> playChannel(IPTVChannel channel) async {
    played.add(channel);
  }
}

void main() {
  // Task 8 fix-up (TV player premium revamp): Ways to Watch briefly lost its
  // only ten-foot entry point when the always-visible LIVE info bar was
  // replaced by the transient ChannelNameOverlay -- the action was re-homed
  // onto AiroTvShell's stage action row, which the grid-first ten-foot
  // layout (showVideoStage: false) never renders. ChannelInfoBar is now
  // restored specifically for that no-stage case (see `showInfoBar` in
  // airo_tv_shell.dart), so this is reachable again. The "a remote-only TV
  // must never offer Cast to another TV" invariant is enforced in
  // IPTVScreen._showWaysToWatch (showCast: !tenFootMode).
  testWidgets('tenFootMode: Ways to Watch excludes Cast to another TV', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final played = <IPTVChannel>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          iptvChannelsProvider.overrideWith((ref) async => _channels),
          streamProbeTransportProvider.overrideWithValue(_FakeProbeTransport()),
          recentlyWatchedChannelsProvider.overrideWith((ref) async => const []),
          streamingStateProvider.overrideWith(
            (ref) => Stream.value(
              StreamingState(
                playbackState: PlaybackState.playing,
                currentChannel: _channels.single,
                isLiveStream: true,
              ),
            ),
          ),
          iptvStreamingServiceProvider.overrideWith((ref) {
            final service = _RecordingStreamingService(played: played);
            ref.onDispose(service.dispose);
            return service;
          }),
        ],
        child: const MaterialApp(home: IPTVScreen(tenFootMode: true)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('channel-info-ways-to-watch')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('ways-to-watch-dialog')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ways-to-watch-cast')),
      findsNothing,
      reason:
          'a remote-only Android TV or Fire TV should not offer to cast '
          'its playback to another television',
    );
  });

  testWidgets(
    'tenFootMode: selecting a channel goes straight to fullscreen playback',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final played = <IPTVChannel>[];
      late final ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            iptvChannelsProvider.overrideWith((ref) async => _channels),
            streamProbeTransportProvider.overrideWithValue(
              _FakeProbeTransport(),
            ),
            recentlyWatchedChannelsProvider.overrideWith(
              (ref) async => const [],
            ),
            streamingStateProvider.overrideWith(
              (ref) => Stream.value(
                StreamingState(
                  playbackState: PlaybackState.idle,
                  isLiveStream: true,
                ),
              ),
            ),
            iptvStreamingServiceProvider.overrideWith((ref) {
              final service = _RecordingStreamingService(played: played);
              ref.onDispose(service.dispose);
              return service;
            }),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(home: IPTVScreen(tenFootMode: true));
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(container.read(isFullscreenModeProvider), isFalse);

      // Select the channel row in the shell's channel table.
      await tester.tap(find.text('Channel One'));
      await tester.pump();

      expect(played.map((channel) => channel.id), ['c1']);
      expect(
        container.read(isFullscreenModeProvider),
        isTrue,
        reason:
            'on TV, choosing a channel should open the full player '
            'directly instead of the small preview stage',
      );
      expect(
        tester
            .widget<VideoPlayerWidget>(find.byType(VideoPlayerWidget))
            .showPictureInPicture,
        isFalse,
        reason:
            'Android TV and Fire TV use a remote-only player where '
            'Picture-in-Picture is not a meaningful action',
      );

      // Fire OS dispatches BACK as both a raw GoBack key and a platform
      // pop-route request. The first event must not exit fullscreen and
      // expose the route to the second event, which would close the app.
      final fullscreenFocus = tester.widget<Focus>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Focus &&
              widget.focusNode?.debugLabel == 'IPTV fullscreen back handler',
        ),
      );
      final rawBackResult = fullscreenFocus.onKeyEvent!.call(
        fullscreenFocus.focusNode!,
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.escape,
          logicalKey: LogicalKeyboardKey.goBack,
          timeStamp: Duration.zero,
        ),
      );
      await tester.pump();
      expect(rawBackResult, KeyEventResult.ignored);
      expect(container.read(isFullscreenModeProvider), isTrue);
      final service =
          container.read(iptvStreamingServiceProvider)
              as _RecordingStreamingService;
      expect(service.stopCount, 0);

      final handled = await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      expect(handled, isTrue);
      expect(
        container.read(isFullscreenModeProvider),
        isTrue,
        reason:
            'the platform half of Fire OS BACK must not independently exit '
            'fullscreen after the player handled the raw half',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(container.read(isFullscreenModeProvider), isFalse);
      expect(find.byKey(const ValueKey('iptv-browse-grid')), findsOneWidget);
      expect(
        service.stopCount,
        1,
        reason:
            'the ten-foot grid shows no video, so leaving the player must not '
            'leave its sound running',
      );

      final immediateDuplicateHandled = await tester.binding.handlePopRoute();
      await tester.pump();
      expect(immediateDuplicateHandled, isTrue);
      expect(find.byKey(const ValueKey('iptv-browse-grid')), findsOneWidget);

      // AFTSSS can repeat the platform half after the old one-second guard
      // elapsed, and can dispatch it more than once. Keep the browse route
      // guarded until the next deliberate raw BACK begins a new operation.
      await tester.pump(const Duration(seconds: 6));
      for (var duplicate = 0; duplicate < 2; duplicate++) {
        final duplicateHandled = await tester.binding.handlePopRoute();
        await tester.pump();
        expect(duplicateHandled, isTrue);
        expect(
          find.byKey(const ValueKey('iptv-browse-grid')),
          findsOneWidget,
          reason: 'a delayed duplicate Fire OS BACK must not close the app',
        );
      }
    },
  );

  testWidgets('television: leaving the app pauses at once and retunes after', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const pipChannel = MethodChannel('com.airo.player/picture_in_picture');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      pipChannel,
      // As on Fire OS: claims support, never opens a window.
      (call) async => call.method == 'isSupported',
    );
    addTearDown(() => messenger.setMockMethodCallHandler(pipChannel, null));

    final played = <IPTVChannel>[];
    final service = _RecordingStreamingService(played: played);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          iptvChannelsProvider.overrideWith((ref) async => _channels),
          streamProbeTransportProvider.overrideWithValue(_FakeProbeTransport()),
          recentlyWatchedChannelsProvider.overrideWith((ref) async => const []),
          streamingStateProvider.overrideWith(
            (ref) => Stream.value(
              StreamingState(
                playbackState: PlaybackState.playing,
                currentChannel: _channels.single,
                isLiveStream: true,
              ),
            ),
          ),
          iptvStreamingServiceProvider.overrideWith((ref) {
            ref.onDispose(service.dispose);
            return service;
          }),
        ],
        child: const MaterialApp(
          home: IPTVScreen(tenFootMode: true, suspendInBackground: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    service.playing = true;

    // Under the Fire OS launcher the activity stays PAUSED, so `inactive` is
    // the only signal. No frame is pumped: a backgrounded app draws none.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.idle();
    expect(service.calls, ['pause']);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.idle();
    expect(service.calls, ['pause']);
    expect(played, [_channels.single]);
  });

  testWidgets(
    'tenFootMode on a tablet: leaving the app keeps the stream playing',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const pipChannel = MethodChannel('com.airo.player/picture_in_picture');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(pipChannel, (call) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(pipChannel, null));

      final played = <IPTVChannel>[];
      final service = _RecordingStreamingService(played: played);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            iptvChannelsProvider.overrideWith((ref) async => _channels),
            streamProbeTransportProvider.overrideWithValue(
              _FakeProbeTransport(),
            ),
            recentlyWatchedChannelsProvider.overrideWith(
              (ref) async => const [],
            ),
            streamingStateProvider.overrideWith(
              (ref) => Stream.value(
                StreamingState(
                  playbackState: PlaybackState.playing,
                  currentChannel: _channels.single,
                  isLiveStream: true,
                ),
              ),
            ),
            iptvStreamingServiceProvider.overrideWith((ref) {
              ref.onDispose(service.dispose);
              return service;
            }),
          ],
          child: const MaterialApp(home: IPTVScreen(tenFootMode: true)),
        ),
      );
      await tester.pumpAndSettle();
      service.playing = true;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.idle();
      expect(service.calls, isNot(contains('pause')));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.idle();
      expect(played, isEmpty);
    },
  );

  testWidgets(
    'tenFootMode: exiting fullscreen never rotates the TV to portrait',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Record every SystemChrome.setPreferredOrientations call.
      final orientationCalls = <List<Object?>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            orientationCalls.add(call.arguments as List<Object?>);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      final played = <IPTVChannel>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            iptvChannelsProvider.overrideWith((ref) async => _channels),
            streamProbeTransportProvider.overrideWithValue(
              _FakeProbeTransport(),
            ),
            recentlyWatchedChannelsProvider.overrideWith(
              (ref) async => const [],
            ),
            streamingStateProvider.overrideWith(
              (ref) => Stream.value(
                StreamingState(
                  playbackState: PlaybackState.idle,
                  isLiveStream: true,
                ),
              ),
            ),
            iptvStreamingServiceProvider.overrideWith((ref) {
              final service = _RecordingStreamingService(played: played);
              ref.onDispose(service.dispose);
              return service;
            }),
          ],
          child: const MaterialApp(home: IPTVScreen(tenFootMode: true)),
        ),
      );
      await tester.pumpAndSettle();

      // Enter fullscreen by selecting a channel, then exit with back.
      // Bounded pumps: the fullscreen player shows a looping buffering
      // spinner, so pumpAndSettle would never settle.
      await tester.tap(find.text('Channel One'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(
        orientationCalls.where(
          (arguments) => arguments.contains('DeviceOrientation.portraitUp'),
        ),
        isEmpty,
        reason:
            'a television must never be asked to rotate to portrait — '
            'seen on Fire TV Stick: display flipped to 1080x1920 after '
            'exiting the full player',
      );
    },
  );

  testWidgets(
    'tenFootMode: D-pad navigates visible transport after playback starts',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final played = <IPTVChannel>[];
      final stateController = StreamController<StreamingState>.broadcast();
      addTearDown(stateController.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            iptvChannelsProvider.overrideWith((ref) async => _channels),
            streamProbeTransportProvider.overrideWithValue(
              _FakeProbeTransport(),
            ),
            recentlyWatchedChannelsProvider.overrideWith(
              (ref) async => const [],
            ),
            streamingStateProvider.overrideWith(
              (ref) => stateController.stream,
            ),
            iptvStreamingServiceProvider.overrideWith((ref) {
              final service = _RecordingStreamingService(played: played);
              ref.onDispose(service.dispose);
              return service;
            }),
          ],
          child: const MaterialApp(home: IPTVScreen(tenFootMode: true)),
        ),
      );
      await tester.pump();
      stateController.add(
        StreamingState(playbackState: PlaybackState.idle, isLiveStream: true),
      );
      await tester.pump();

      await tester.tap(find.text('Channel One'));
      await tester.pump(const Duration(milliseconds: 400));
      stateController.add(
        StreamingState(
          playbackState: PlaybackState.playing,
          isLiveStream: true,
          currentChannel: _channels.single,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final opacity = tester.widget<AnimatedOpacity>(
        find.byKey(const ValueKey('iptv-player-controls-opacity')),
      );
      expect(
        opacity.opacity,
        1,
        reason: 'Watch chrome is on screen as soon as playback starts',
      );

      final backHandler = tester
          .widget<Focus>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is Focus &&
                  widget.focusNode?.debugLabel ==
                      'IPTV fullscreen back handler',
            ),
          )
          .focusNode!;
      // Sony Bravia / Fire OS restore the first focusable in the window —
      // this Back-only ancestor — after Flutter has already claimed Pause.
      if (backHandler.canRequestFocus) {
        backHandler.requestFocus();
        await tester.pump();
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      expect(
        backHandler.hasPrimaryFocus,
        isFalse,
        reason:
            'D-pad must leave the full-screen Back handler and land on '
            'the visible transport; otherwise the remote looks dead while '
            'Pause/Play is on screen',
      );
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        anyOf('player center control', 'player restart'),
      );
    },
  );

  testWidgets(
    'tenFootMode: the D-pad still reaches the player after rebuilds while '
    'fullscreen (regression: an outer focus node re-requested focus on '
    'every build, permanently stealing it back from the player once live '
    'playback started rebuilding for buffering/position updates)',
    (tester) async {
      tester.view.physicalSize = const Size(960, 540);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final played = <IPTVChannel>[];
      final stateController = StreamController<StreamingState>.broadcast();
      addTearDown(stateController.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            iptvChannelsProvider.overrideWith((ref) async => _channels),
            streamProbeTransportProvider.overrideWithValue(
              _FakeProbeTransport(),
            ),
            recentlyWatchedChannelsProvider.overrideWith(
              (ref) async => const [],
            ),
            streamingStateProvider.overrideWith(
              (ref) => stateController.stream,
            ),
            iptvStreamingServiceProvider.overrideWith((ref) {
              final service = _RecordingStreamingService(played: played);
              ref.onDispose(service.dispose);
              return service;
            }),
          ],
          child: const MaterialApp(home: IPTVScreen(tenFootMode: true)),
        ),
      );
      await tester.pump();
      stateController.add(
        StreamingState(playbackState: PlaybackState.idle, isLiveStream: true),
      );
      await tester.pump();

      await tester.tap(find.text('Channel One'));
      await tester.pump(const Duration(milliseconds: 400));
      stateController.add(
        StreamingState(
          playbackState: PlaybackState.playing,
          isLiveStream: true,
          currentChannel: _channels.single,
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));

      // The player only organically claims focus from the outer Back-only
      // node once its own controls-auto-hide timer fires and calls
      // requestFocus() (VideoPlayerWidget._controlsHideDelay = 4s) -- so
      // clear that first, same as real playback would.
      await tester.pump(const Duration(seconds: 5));

      // Now simulate the rebuilds live playback drives constantly once a
      // channel is playing (buffering/position/quality updates) -- exactly
      // what used to let the outer Back-only focus node re-request and
      // steal focus back from the player on every single one of them.
      for (var i = 0; i < 5; i++) {
        stateController.add(
          StreamingState(
            playbackState: PlaybackState.playing,
            isLiveStream: true,
            currentChannel: _channels.single,
            position: Duration(seconds: i),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(
        find.text('Channel One'),
        findsWidgets,
        reason:
            'sanity check: the streamed state must have actually '
            'propagated before testing the key event',
      );

      // Controls may still be up after the idle wait when Pause holds focus.
      // Down from the video opens the Mini Guide; a first Down only closes
      // the transport. Either way the guide proves the key reached the player.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      if (find.byType(TvMiniGuideOverlay).evaluate().isEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }

      expect(
        find.byType(TvMiniGuideOverlay),
        findsOneWidget,
        reason:
            'Down must still reach the player\'s TvInputHandler after '
            'several rebuilds, not just on the first frame of fullscreen',
      );
    },
  );
}
