import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_player/platform_player.dart';
import 'package:feature_iptv/application/player_backgrounding_coordinator.dart';

StreamingState _playingState({bool audioOnlyChannel = false}) => StreamingState(
  playbackState: PlaybackState.playing,
  currentChannel: IPTVChannel(
    id: 'c1',
    name: 'Test',
    streamUrl: 'https://example.com/s.m3u8',
    isAudioOnly: audioOnlyChannel,
  ),
);

void main() {
  group('PlayerBackgroundingCoordinator', () {
    test('backgrounding with PiP already active does nothing', () async {
      var requestEnterCalled = false;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => true,
        isSupported: () async => true,
        requestEnter: () async {
          requestEnterCalled = true;
          return true;
        },
        setAudioOnly: (_) async => fail('audio-only should not be set'),
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(requestEnterCalled, isFalse);
    });

    test('playing arms native auto-enter PiP', () async {
      final autoEnterCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async => true,
        setAutoEnter: (enabled) async => autoEnterCalls.add(enabled),
        setAudioOnly: (_) async {},
      );

      coordinator.onStreamingStateChanged(_playingState());
      // Arming is async (checks isSupported first).
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(autoEnterCalls, [true]);
    });

    test('playback stopping disarms native auto-enter PiP', () async {
      final autoEnterCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async => true,
        setAutoEnter: (enabled) async => autoEnterCalls.add(enabled),
        setAudioOnly: (_) async {},
      );

      coordinator.onStreamingStateChanged(_playingState());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      coordinator.onStreamingStateChanged(
        StreamingState(playbackState: PlaybackState.idle),
      );
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(autoEnterCalls, [true, false]);
    });

    test('manual audio-only toggle disarms native auto-enter PiP', () async {
      final autoEnterCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async => true,
        setAutoEnter: (enabled) async => autoEnterCalls.add(enabled),
        setAudioOnly: (_) async {},
      );

      coordinator.onStreamingStateChanged(_playingState());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      coordinator.manualAudioOnlyToggled(true);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(autoEnterCalls, [true, false]);
    });

    test('PiP unsupported never arms native auto-enter', () async {
      final autoEnterCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => false,
        requestEnter: () async => false,
        setAutoEnter: (enabled) async => autoEnterCalls.add(enabled),
        setAudioOnly: (_) async {},
      );

      coordinator.onStreamingStateChanged(_playingState());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(autoEnterCalls, isEmpty);
    });

    test('disabled PiP preference never arms native auto-enter', () async {
      final autoEnterCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        isPictureInPictureEnabled: () => false,
        requestEnter: () async => true,
        setAutoEnter: (enabled) async => autoEnterCalls.add(enabled),
        setAudioOnly: (_) async {},
      );

      coordinator.onStreamingStateChanged(_playingState());
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(autoEnterCalls, isEmpty);
    });

    test('backgrounding with no prior manual toggle tries PiP first', () async {
      var requestEnterCalled = false;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async {
          requestEnterCalled = true;
          return true;
        },
        setAudioOnly: (_) async => fail('audio-only should not be set'),
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(requestEnterCalled, isTrue);
    });

    test('PiP unsupported falls back to audio-only', () async {
      bool? audioOnlySet;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => false,
        requestEnter: () async => fail('requestEnter should not be called'),
        setAudioOnly: (enabled) async => audioOnlySet = enabled,
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(audioOnlySet, isTrue);
    });

    test('disabled PiP preference falls back to audio-only', () async {
      var requestEnterCalled = false;
      bool? audioOnlySet;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        isPictureInPictureEnabled: () => false,
        requestEnter: () async {
          requestEnterCalled = true;
          return true;
        },
        setAudioOnly: (enabled) async => audioOnlySet = enabled,
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(requestEnterCalled, isFalse);
      expect(audioOnlySet, isTrue);
    });

    group('suspendInBackground (television)', () {
      late List<String> calls;
      late PlayerBackgroundingCoordinator coordinator;

      setUp(() {
        calls = [];
        coordinator = PlayerBackgroundingCoordinator(
          isActive: () async => false,
          isSupported: () async => false,
          requestEnter: () async => false,
          setAutoEnter: (_) async {},
          setAudioOnly: (enabled) async => calls.add('audioOnly $enabled'),
          suspendPlayback: (_) async => calls.add('suspend'),
          restorePlayback: (state) async =>
              calls.add('restore ${state.currentChannel?.id}'),
        )..suspendInBackground = true;
      });

      Future<void> send(AppLifecycleState state, StreamingState streaming) =>
          coordinator.onLifecycleStateChanged(state, streaming);

      test('suspends instead of audio-only, then restores once', () async {
        await send(AppLifecycleState.inactive, _playingState());
        expect(calls, ['suspend'], reason: 'Fire OS may never send paused');
        await send(AppLifecycleState.paused, _playingState());
        expect(calls, ['suspend']);

        final paused = StreamingState(playbackState: PlaybackState.paused);
        await send(AppLifecycleState.resumed, paused);
        await send(AppLifecycleState.resumed, paused);
        expect(calls, ['suspend', 'restore c1']);
      });

      for (final phase in [PlaybackState.loading, PlaybackState.buffering]) {
        test('suspends a stream that is still ${phase.name}', () async {
          await send(
            AppLifecycleState.paused,
            _playingState().copyWith(playbackState: phase),
          );
          expect(calls, ['suspend']);
        });
      }

      test('leaves a stream the viewer paused alone', () async {
        final paused = _playingState().copyWith(
          playbackState: PlaybackState.paused,
        );
        await send(AppLifecycleState.paused, paused);
        await send(AppLifecycleState.resumed, paused);
        expect(calls, isEmpty);
      });

      test('never arms PiP, which Fire OS claims to support', () async {
        final armed = <bool>[];
        coordinator = PlayerBackgroundingCoordinator(
          isSupported: () async => true,
          setAutoEnter: (enabled) async => armed.add(enabled),
          suspendPlayback: (_) async => calls.add('suspend'),
        );
        coordinator.onStreamingStateChanged(_playingState());
        await pumpEventQueue();
        coordinator.suspendInBackground = true;
        await pumpEventQueue();
        expect(armed, [true, false]);

        coordinator.onStreamingStateChanged(_playingState());
        await send(AppLifecycleState.inactive, _playingState());
        expect(armed, [true, false]);
        expect(calls, ['suspend']);
      });

      test('respects a manual audio-only choice', () async {
        coordinator.manualAudioOnlyToggled(true);
        await send(AppLifecycleState.paused, _playingState());
        expect(calls, ['audioOnly true']);
      });
    });

    test('PiP denied at request time falls back to audio-only', () async {
      bool? audioOnlySet;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async => false,
        setAudioOnly: (enabled) async => audioOnlySet = enabled,
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(audioOnlySet, isTrue);
    });

    test('prior manual audio-only toggle skips PiP entirely', () async {
      var requestEnterCalled = false;
      bool? audioOnlySet;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => true,
        requestEnter: () async {
          requestEnterCalled = true;
          return true;
        },
        setAudioOnly: (enabled) async => audioOnlySet = enabled,
      );

      coordinator.manualAudioOnlyToggled(true);
      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );

      expect(requestEnterCalled, isFalse);
      expect(audioOnlySet, isTrue);
    });

    test('not playing: backgrounding does nothing', () async {
      var called = false;
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async {
          called = true;
          return true;
        },
        requestEnter: () async => true,
        setAudioOnly: (_) async {},
      );

      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        StreamingState(playbackState: PlaybackState.idle),
      );

      expect(called, isFalse);
    });

    test(
      'resuming from auto audio-only clears audio-only automatically',
      () async {
        final audioOnlyCalls = <bool>[];
        final coordinator = PlayerBackgroundingCoordinator(
          isActive: () async => false,
          isSupported: () async => false,
          requestEnter: () async => false,
          setAudioOnly: (enabled) async => audioOnlyCalls.add(enabled),
        );

        await coordinator.onLifecycleStateChanged(
          AppLifecycleState.paused,
          _playingState(),
        );
        await coordinator.onLifecycleStateChanged(
          AppLifecycleState.resumed,
          _playingState(),
        );

        expect(audioOnlyCalls, [true, false]);
      },
    );

    test(
      'resuming after a manual audio-only toggle leaves it enabled',
      () async {
        final audioOnlyCalls = <bool>[];
        final coordinator = PlayerBackgroundingCoordinator(
          isActive: () async => false,
          isSupported: () async => true,
          requestEnter: () async => true,
          setAudioOnly: (enabled) async => audioOnlyCalls.add(enabled),
        );

        coordinator.manualAudioOnlyToggled(true);
        await coordinator.onLifecycleStateChanged(
          AppLifecycleState.paused,
          _playingState(),
        );
        await coordinator.onLifecycleStateChanged(
          AppLifecycleState.resumed,
          _playingState(),
        );

        expect(audioOnlyCalls, [true]);
      },
    );

    test('resume clears stuck auto audio-only even if playback stopped while '
        'backgrounded', () async {
      final audioOnlyCalls = <bool>[];
      final coordinator = PlayerBackgroundingCoordinator(
        isActive: () async => false,
        isSupported: () async => false,
        requestEnter: () async => false,
        setAudioOnly: (enabled) async => audioOnlyCalls.add(enabled),
      );

      // Backgrounding while playing triggers the auto audio-only
      // fallback (PiP unsupported).
      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.paused,
        _playingState(),
      );
      expect(audioOnlyCalls, [true]);

      // Playback stopped while backgrounded (stream error, lock-screen
      // pause, buffering timeout, playlist end) before the app resumed.
      await coordinator.onLifecycleStateChanged(
        AppLifecycleState.resumed,
        StreamingState(playbackState: PlaybackState.idle),
      );

      expect(audioOnlyCalls, [true, false]);
    });

    test(
      'rapid paused-then-resumed does not strand the app in audio-only',
      () async {
        final audioOnlyCalls = <bool>[];
        final decisionResolved = Completer<void>();
        final coordinator = PlayerBackgroundingCoordinator(
          isActive: () async => false,
          isSupported: () async => true,
          requestEnter: () async {
            // Simulate the backgrounding decision not yet having resolved
            // when the resume event fires.
            await decisionResolved.future;
            return false;
          },
          setAudioOnly: (enabled) async => audioOnlyCalls.add(enabled),
        );

        // Issue both calls without awaiting the first, so they overlap.
        final backgroundingFuture = coordinator.onLifecycleStateChanged(
          AppLifecycleState.paused,
          _playingState(),
        );
        final resumeFuture = coordinator.onLifecycleStateChanged(
          AppLifecycleState.resumed,
          _playingState(),
        );

        // Now let the in-flight backgrounding decision resolve.
        decisionResolved.complete();
        await backgroundingFuture;
        await resumeFuture;

        // Serialized execution means backgrounding must fully apply (and
        // set audio-only) before resume runs and clears it again.
        expect(audioOnlyCalls, [true, false]);
      },
    );
  });
}
