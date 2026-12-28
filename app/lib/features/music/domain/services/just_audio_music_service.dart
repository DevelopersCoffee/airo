import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'music_service.dart';

/// JustAudio implementation of MusicService
class JustAudioMusicService implements MusicService {
  JustAudioMusicService({AudioPlayer? player})
    : _audioPlayer = player ?? AudioPlayer();

  /// Shown when a track's audio cannot be fetched or decoded.
  static const loadFailedMessage =
      "This song couldn't be played. Check your connection and try again.";

  /// Shown when a track carries no audio address at all.
  static const noSourceMessage = 'This song has no audio to play.';

  final AudioPlayer _audioPlayer;
  final _changes = StreamController<void>.broadcast();
  final _subscriptions = <StreamSubscription<void>>[];
  List<MusicTrack> _queue = const [];
  int _currentIndex = -1;
  bool _isLoading = false;
  String? _errorMessage;

  /// Identifies the latest request, so a slow failure of a track the person
  /// has already skipped cannot overwrite the state of the one they chose.
  int _request = 0;

  @override
  Future<void> initialize() async {
    if (_subscriptions.isNotEmpty) return;
    _subscriptions.add(
      _audioPlayer.processingStateStream.listen((state) {
        if (state == ProcessingState.completed) unawaited(_onCompleted());
      }, onError: (Object _) {}),
    );
    // A stream that drops part-way through a song. Failures while a track is
    // still loading are thrown by setUrl and handled in playQueue.
    _subscriptions.add(
      _audioPlayer.errorStream.listen((error) {
        if (_isLoading || _currentIndex < 0) return;
        debugPrint('[MUSIC] Playback stopped: $error');
        unawaited(_fail(_request, loadFailedMessage));
      }),
    );
  }

  Future<void> _onCompleted() async {
    if (_currentIndex < _queue.length - 1) {
      await next();
      return;
    }
    // Without this the player stays "playing" at the end of the last track and
    // the button offers Pause for silence.
    await pause();
    await seek(Duration.zero);
  }

  @override
  Future<void> playTrack(MusicTrack track) => playQueue([track]);

  @override
  Future<void> playQueue(List<MusicTrack> tracks, {int startIndex = 0}) async {
    if (tracks.isEmpty) return;

    final request = ++_request;
    _queue = List.unmodifiable(tracks);
    _currentIndex = startIndex.clamp(0, tracks.length - 1);
    _errorMessage = null;
    _isLoading = true;
    _notify();

    final track = _queue[_currentIndex];
    final url = track.streamUrl;
    try {
      if (url == null) {
        await _fail(request, noSourceMessage);
        return;
      }
      await _audioPlayer.setUrl(url);
      if (request != _request) return;
      _isLoading = false;
      _notify();
      // Completes only when playback pauses or ends.
      await _audioPlayer.play();
    } catch (error) {
      if (request != _request || error is PlayerInterruptedException) return;
      debugPrint('[MUSIC] Could not play ${track.title}: $error');
      await _fail(request, loadFailedMessage);
    }
  }

  Future<void> _fail(int request, String message) async {
    if (request != _request) return;
    _isLoading = false;
    _errorMessage = message;
    // Silences whatever was playing before; the screen now names this track.
    await pause();
  }

  @override
  Future<void> pause() async {
    try {
      await _audioPlayer.pause();
    } catch (e) {
      debugPrint('[MUSIC] Error pausing: $e');
    }
    _notify();
  }

  /// Continues the current track, or tries it again if it failed.
  @override
  Future<void> resume() async {
    if (_errorMessage != null) {
      await playQueue(_queue, startIndex: _currentIndex);
      return;
    }
    try {
      await _audioPlayer.play();
    } catch (e) {
      debugPrint('[MUSIC] Error resuming: $e');
      await _fail(_request, loadFailedMessage);
    }
  }

  @override
  Future<void> stop() async {
    _request++;
    _currentIndex = -1;
    _queue = const [];
    _isLoading = false;
    _errorMessage = null;
    try {
      await _audioPlayer.stop();
    } catch (e) {
      debugPrint('[MUSIC] Error stopping: $e');
    }
    _notify();
  }

  @override
  Future<void> next() async {
    if (_currentIndex < _queue.length - 1) {
      await playQueue(_queue, startIndex: _currentIndex + 1);
    }
  }

  @override
  Future<void> previous() async {
    if (_currentIndex > 0) {
      await playQueue(_queue, startIndex: _currentIndex - 1);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    try {
      await _audioPlayer.seek(position);
    } catch (e) {
      debugPrint('[MUSIC] Error seeking: $e');
    }
    _notify();
  }

  @override
  Future<void> setVolume(double volume) async {
    try {
      await _audioPlayer.setVolume(volume.clamp(0.0, 1.0));
    } catch (e) {
      debugPrint('[MUSIC] Error setting volume: $e');
    }
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  @override
  Stream<MusicPlayerState> getStateStream() {
    late final StreamController<MusicPlayerState> controller;
    var subscriptions = <StreamSubscription<void>>[];
    void emit(Object? _) => controller.add(_buildPlayerState());

    controller = StreamController<MusicPlayerState>(
      onListen: () {
        emit(null);
        subscriptions = [
          _changes.stream.listen(emit),
          _audioPlayer.playerStateStream.listen(emit, onError: (Object _) {}),
          // Player state alone does not change while a song plays, so the
          // progress bar needs the position as its own source.
          _audioPlayer
              .createPositionStream(
                minPeriod: const Duration(milliseconds: 500),
                maxPeriod: const Duration(milliseconds: 500),
              )
              .listen(emit, onError: (Object _) {}),
        ];
      },
      onCancel: () async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      },
    );
    return controller.stream.distinct();
  }

  MusicPlayerState _buildPlayerState() {
    final currentTrack = _currentIndex >= 0 && _currentIndex < _queue.length
        ? _queue[_currentIndex]
        : null;
    // Until the new track is ready the player still reports the old one.
    final isReady = !_isLoading && _errorMessage == null;

    return MusicPlayerState(
      currentTrack: currentTrack,
      isPlaying: isReady && _audioPlayer.playing,
      position: isReady ? _audioPlayer.position : Duration.zero,
      duration:
          (isReady ? _audioPlayer.duration : null) ??
          currentTrack?.duration ??
          Duration.zero,
      queue: _queue,
      currentIndex: _currentIndex,
      isLoading: _isLoading,
      errorMessage: _errorMessage,
    );
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _changes.close();
    await _audioPlayer.dispose();
  }
}
