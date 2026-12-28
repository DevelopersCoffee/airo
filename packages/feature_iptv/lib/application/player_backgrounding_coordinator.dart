import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:platform_player/platform_player.dart';

import 'providers/iptv_providers.dart';
import 'providers/picture_in_picture_preference_provider.dart';

/// Decides what happens to live playback when the app is backgrounded:
/// PiP is attempted first, audio-only is the fallback (spec Goal 5). A
/// manual audio-only toggle (set before backgrounding) always wins and
/// skips the PiP attempt.
///
/// PiP entry must be *armed before* the user leaves the app: by the time
/// Flutter reports `AppLifecycleState.paused`, the Android Activity is no
/// longer resumed and `enterPictureInPictureMode()` throws
/// `IllegalStateException`. So while playback is active this coordinator
/// arms native auto-enter ([AiroNativePictureInPicture.setAutoEnterEnabled],
/// which maps to `PictureInPictureParams.setAutoEnterEnabled` on API 31+
/// and an `onUserLeaveHint` entry on API 26–30). The paused handler then
/// only confirms PiP engaged ([AiroNativePictureInPicture.isActive]) or
/// falls back to audio-only.
///
/// On a television ([suspendInBackground]) the audio-only fallback is wrong:
/// it leaves sound playing over the launcher or another app. There, playback
/// is suspended instead and picked up again when the app returns. That
/// happens on `inactive`, not `paused`: the Fire OS launcher can hold the
/// activity in its PAUSED state indefinitely, so `paused` may never arrive.
/// PiP is not armed there either: Fire OS reports the feature as supported but
/// opens no window, which left playback running unseen.
class PlayerBackgroundingCoordinator {
  PlayerBackgroundingCoordinator({
    Future<bool> Function()? isSupported,
    bool Function()? isPictureInPictureEnabled,
    Future<bool> Function()? requestEnter,
    Future<bool> Function()? isActive,
    Future<void> Function(bool enabled)? setAutoEnter,
    Future<void> Function(bool enabled)? setAudioOnly,
    Future<void> Function(StreamingState streaming)? suspendPlayback,
    Future<void> Function(StreamingState streaming)? restorePlayback,
  }) : _isSupported = isSupported ?? AiroNativePictureInPicture.isSupported,
       _isPictureInPictureEnabled = isPictureInPictureEnabled ?? (() => true),
       _requestEnter = requestEnter ?? AiroNativePictureInPicture.requestEnter,
       _isActive = isActive ?? AiroNativePictureInPicture.isActive,
       _setAutoEnter =
           setAutoEnter ?? AiroNativePictureInPicture.setAutoEnterEnabled,
       _setAudioOnly = setAudioOnly ?? AiroBackgroundAudioMode.setEnabled,
       _suspendPlayback = suspendPlayback ?? ((_) async {}),
       _restorePlayback = restorePlayback ?? ((_) async {});

  final Future<bool> Function() _isSupported;
  final bool Function() _isPictureInPictureEnabled;
  final Future<bool> Function() _requestEnter;
  final Future<bool> Function() _isActive;
  final Future<void> Function(bool enabled) _setAutoEnter;
  final Future<void> Function(bool enabled) _setAudioOnly;
  final Future<void> Function(StreamingState streaming) _suspendPlayback;
  final Future<void> Function(StreamingState streaming) _restorePlayback;

  /// Suspend playback in the background rather than continuing in PiP or
  /// audio-only.
  bool get suspendInBackground => _suspendInBackground;
  bool _suspendInBackground = false;
  set suspendInBackground(bool value) {
    if (value == _suspendInBackground) return;
    _suspendInBackground = value;
    unawaited(_syncAutoEnterArming());
  }

  /// Playback as it was when [suspendInBackground] suspended it, until it is
  /// restored on resume.
  StreamingState? _suspended;

  bool _manualAudioOnly = false;
  bool _autoAudioOnlyActive = false;
  bool _autoEnterArmed = false;
  bool _lastPlaying = false;
  Future<void> _pending = Future<void>.value();

  /// Called by the manual audio-only toggle in the player controls.
  void manualAudioOnlyToggled(bool enabled) {
    _manualAudioOnly = enabled;
    unawaited(_syncAutoEnterArming());
  }

  /// Called when the streaming state changes. Arms native auto-enter PiP
  /// while playback is active (and no manual audio-only override) so a
  /// Home press enters PiP natively; disarms when playback stops.
  void onStreamingStateChanged(StreamingState streaming) {
    _lastPlaying = streaming.isPlaying;
    unawaited(_syncAutoEnterArming());
  }

  /// Called when the user changes the automatic PiP playback preference.
  void onPictureInPicturePreferenceChanged(bool enabled) {
    unawaited(_syncAutoEnterArming());
  }

  Future<void> _syncAutoEnterArming() async {
    final shouldArm =
        _lastPlaying &&
        !_suspendInBackground &&
        !_manualAudioOnly &&
        _isPictureInPictureEnabled() &&
        await _isSupported();
    if (shouldArm == _autoEnterArmed) return;
    _autoEnterArmed = shouldArm;
    await _setAutoEnter(shouldArm);
  }

  /// Serializes lifecycle decisions so overlapping calls (e.g. a rapid
  /// paused -> resumed flicker) never run concurrently. Without this, a
  /// `resumed` call could observe `_autoAudioOnlyActive == false` and no-op
  /// while an earlier, still in-flight `paused` call later sets it to
  /// `true`, stranding the app in audio-only after it's already back in the
  /// foreground.
  Future<void> onLifecycleStateChanged(
    AppLifecycleState state,
    StreamingState streaming,
  ) {
    final result = _pending.then((_) => _process(state, streaming));
    // Keep the chain alive even if a call throws, without swallowing the
    // error for the original caller (who awaits `result`, not `_pending`).
    _pending = result.catchError((_) {});
    return result;
  }

  Future<void> _process(
    AppLifecycleState state,
    StreamingState streaming,
  ) async {
    _lastPlaying = streaming.isPlaying;
    if (suspendInBackground &&
        !_manualAudioOnly &&
        (state == AppLifecycleState.inactive ||
            state == AppLifecycleState.paused)) {
      await _handleSuspend(streaming);
    } else if (state == AppLifecycleState.paused) {
      // Only entering the background requires active playback; resuming
      // must always run so a stuck auto audio-only state can be cleared
      // even if playback stopped (error, lock-screen pause, buffering
      // timeout, playlist end) while backgrounded.
      if (!streaming.isPlaying) return;
      await _handleBackgrounding();
    } else if (state == AppLifecycleState.resumed) {
      await _handleResume();
    }
  }

  Future<void> _handleSuspend(StreamingState streaming) async {
    // A stream still opening or rebuffering would otherwise become audible
    // after the viewer has already left.
    final active =
        streaming.isPlaying || streaming.isLoading || streaming.isBuffering;
    if (_suspended != null || !active) return;
    _suspended = streaming;
    await _suspendPlayback(streaming);
  }

  Future<void> _handleBackgrounding() async {
    if (_manualAudioOnly) {
      await _setAudioOnly(true);
      return;
    }

    if (!_isPictureInPictureEnabled()) {
      _autoAudioOnlyActive = true;
      await _setAudioOnly(true);
      return;
    }

    // The normal path: native auto-enter (armed while playback started)
    // already put the app into PiP by the time this paused callback runs.
    if (await _isActive()) return;

    // Last-chance attempt for hosts without native auto-enter (e.g. iOS,
    // where AVPictureInPictureController can still start from here).
    if (await _isSupported() && await _requestEnter()) {
      return;
    }

    _autoAudioOnlyActive = true;
    await _setAudioOnly(true);
  }

  Future<void> _handleResume() async {
    final suspended = _suspended;
    if (suspended != null) {
      _suspended = null;
      await _restorePlayback(suspended);
    }
    if (_autoAudioOnlyActive) {
      _autoAudioOnlyActive = false;
      await _setAudioOnly(false);
    }
    // Manual audio-only persists across resume until the user toggles it
    // off themselves.
  }
}

final playerBackgroundingCoordinatorProvider =
    Provider<PlayerBackgroundingCoordinator>((ref) {
      final coordinator = PlayerBackgroundingCoordinator(
        isPictureInPictureEnabled: () =>
            ref.read(pictureInPicturePreferenceProvider),
        suspendPlayback: (streaming) {
          final service = ref.read(iptvStreamingServiceProvider);
          // pause() cannot cancel an open that is still in flight.
          return streaming.isLoading ? service.stop() : service.pause();
        },
        restorePlayback: (streaming) async {
          final service = ref.read(iptvStreamingServiceProvider);
          final channel = streaming.currentChannel;
          if (channel == null) return;
          // Always retune live channels: even a few seconds of pause can push
          // the delay past the auto-resync threshold, and that resync was seen
          // to leave the picture frozen. On-demand content continues from
          // where it was paused.
          if (streaming.isLiveStream || streaming.isLoading) {
            await service.playChannel(channel);
          } else {
            await service.resume();
          }
        },
      );
      // The single native PiP state-change subscription for the whole
      // session, mirrored into pictureInPictureActiveProvider so any widget
      // can switch to a video-only layout while PiP is up (#1002). Owning
      // it here (session scope) instead of in individual widgets avoids
      // competing subscribers on AiroNativePictureInPicture's single
      // handler slot.
      AiroNativePictureInPicture.setStateChangeHandler((isActive) {
        ref.read(pictureInPictureActiveProvider.notifier).state = isActive;
      });
      ref.onDispose(
        () => AiroNativePictureInPicture.setStateChangeHandler(null),
      );
      ref.listen<AppLifecycleState>(appLifecycleStateProvider, (
        previous,
        next,
      ) {
        final streaming = ref.read(streamingStateProvider).value;
        if (streaming != null) {
          coordinator.onLifecycleStateChanged(next, streaming);
        }
      });
      // Arms/disarms native auto-enter PiP as playback starts/stops — PiP
      // entry must be armed before the user backgrounds the app (see the
      // coordinator's class doc).
      ref.listen<AsyncValue<StreamingState>>(streamingStateProvider, (
        previous,
        next,
      ) {
        final streaming = next.value;
        if (streaming != null) {
          coordinator.onStreamingStateChanged(streaming);
        }
      });
      ref.listen<bool>(pictureInPicturePreferenceProvider, (previous, next) {
        coordinator.onPictureInPicturePreferenceChanged(next);
      });
      return coordinator;
    });
