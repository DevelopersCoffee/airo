import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_player/platform_player.dart';
import 'package:platform_streams/platform_streams.dart';

import 'audio_context.dart';
import 'platform_media_logger.dart';
import 'streaming_error_diagnostic_mapping.dart';
import 'streaming_media_session_delegate.dart';
import 'video_player_airo_playback_engine.dart';

/// Video Player implementation of IPTV Streaming Service
///
/// Optimizations implemented:
/// 1. Adaptive bitrate via HLS/DASH support
/// 2. Buffer monitoring and health tracking
/// 3. Fast initial load with preloading
/// 4. Auto-retry on network errors
/// 5. Seamless quality switching
/// 6. Background audio mode
/// 7. Audio context integration (pauses music during video)
class VideoPlayerStreamingService implements IPTVStreamingService {
  static const _deadStreamTerminalMessage =
      'This channel may be blocked in your region or not currently broadcasting.';

  final AiroPlaybackEngine _engine;
  final StreamingConfig _config;
  final AudioContextManager _audioContext;
  final Duration _failoverBackoffBase;
  final AiroPlaybackRetryPolicy _autoRetryPolicy;

  /// Play / public builds stay on a single source. airo-pro turns this on
  /// via [ProFeature.multiSourceFailover].
  final bool enableMultiSourceFailover;
  final _stateController = StreamController<StreamingState>.broadcast();

  StreamingState _state = StreamingState();
  Timer? _bufferMonitor;
  Timer? _metricsTimer;
  bool _diagnosticsPollInFlight = false;
  DateTime? _loadStartTime;
  bool _isBackgroundAudioMode = false;

  /// True for an instance that shares the device with another
  /// already-playing instance (MultiView tiles, Mini Guide preview) — an
  /// app-level mute already keeps only one surface audible (see
  /// [setVolume]/[toggleMute]), so this instance must not also compete for
  /// exclusive Android/iOS audio focus, and [playChannel] must not request
  /// [AudioFocusType.video]. Without it, the platform's own focus-loss
  /// handling silently pauses whichever instance loses that fight —
  /// freezing its video, not just its audio — and nothing in this class's
  /// own state ever reflects that external pause, so raising this
  /// instance's volume afterward does not un-freeze it.
  final bool _mixWithOthers;

  // Live edge detection (P0-1 through P0-4)
  final LiveEdgeDetector _liveEdgeDetector;

  StreamSubscription<AiroPlaybackState>? _engineSubscription;
  // Scoped to the channel/item id it was attached for so it doesn't leak
  // onto unrelated subsequent playChannel() calls (see
  // attachExternalSubtitle() and playChannel()).
  String? _pendingExternalSubtitleChannelId;
  AiroPlaybackExternalSubtitle? _pendingExternalSubtitle;
  AiroPlaybackExternalSubtitle? _activeExternalSubtitle;
  int _requestCounter = 0;

  /// Bounded auto-reconnect for retry-eligible failures (CV-001 /
  /// [AiroPlaybackRetryStateMachine]). Manual "Try Again" stays separate
  /// and is rate-limited by [StreamingConfig.retryDelay].
  late final AiroPlaybackRetryStateMachine _autoRetryMachine;
  Timer? _autoRetryTimer;

  /// Invalidates in-flight auto-retry timers when the user changes channel,
  /// stops playback, or starts a new open attempt.
  int _playbackSessionId = 0;

  /// How long a channel that has not played yet may keep retrying. One open can
  /// time out after 12 seconds, so the full retry cycle meant close to a minute
  /// of loading before the viewer learned that the channel is down.
  final Duration _startupBudget;

  /// Started when a channel is picked, null once it has played.
  Stopwatch? _startup;

  /// Prevents engine error spam from re-entering recovery while a decision
  /// is already being applied.
  bool _recoveryInFlight = false;

  /// Per-channel multi-source failover session, rebuilt on every fresh
  /// [playChannel] and preserved across [retry] so "Try Again" advances
  /// to an untried source instead of resubmitting a dead URL.
  AiroMultiSourceFailoverController? _failoverController;
  final Map<String, String> _lastWorkingSourceIdsByChannel = {};

  VideoPlayerStreamingService({
    AiroPlaybackEngine? engine,
    this._config = StreamingConfig.youtube,
    AudioContextManager? audioContext,
    LiveEdgeConfig? liveEdgeConfig,
    this._failoverBackoffBase = const Duration(milliseconds: 250),
    AiroPlaybackRetryPolicy? autoRetryPolicy,
    this._startupBudget = const Duration(seconds: 10),
    this.mediaSessionDelegate,
    this.enableMultiSourceFailover = false,
    bool mixWithOthers = false,
  }) : // Public constructor label kept independent of the private field so
       // callers outside this library can pass it by name.
       // ignore: prefer_initializing_formals
       _mixWithOthers = mixWithOthers,
       _engine = engine ?? VideoPlayerAiroPlaybackEngine(),
       _audioContext = audioContext ?? AudioContextManager(),
       _autoRetryPolicy = autoRetryPolicy ?? const AiroPlaybackRetryPolicy(),
       _liveEdgeDetector = LiveEdgeDetector(config: liveEdgeConfig) {
    _autoRetryMachine = AiroPlaybackRetryStateMachine(policy: _autoRetryPolicy);
    _setupLiveEdgeCallbacks();
    _engineSubscription = _engine.states.listen(_onEngineStateUpdate);
  }

  /// Optional OS media-session reporter (e.g. Android TV's `audio_service`
  /// handler). Settable after construction because the host-side handler is
  /// initialized asynchronously at app startup, while this service may
  /// already exist. Null (the default) means "no media session host" —
  /// playback behavior is unchanged.
  StreamingMediaSessionDelegate? mediaSessionDelegate;

  /// Notifies the media-session delegate without ever letting a host-side
  /// failure affect playback. Reporting is best-effort by design: a broken
  /// notification must not break the stream.
  Future<void> _notifyMediaSession(
    Future<void> Function(StreamingMediaSessionDelegate delegate) call,
  ) async {
    final delegate = mediaSessionDelegate;
    if (delegate == null) return;
    try {
      await call(delegate);
    } catch (e) {
      PlatformMediaLogger.info(
        'Media session delegate error: $e',
        tag: 'MEDIA_SESSION',
      );
    }
  }

  void _setupLiveEdgeCallbacks() {
    _liveEdgeDetector.onStateUpdate = _handleLiveEdgeUpdate;
    _liveEdgeDetector.onDriftDetected = _handleDriftDetected;
    _liveEdgeDetector.onDriftWarning = _handleDriftWarning;
  }

  void _handleLiveEdgeUpdate(LiveEdgeState liveState) {
    _updateState(
      _state.copyWith(
        isLiveStream: liveState.isLiveStream,
        liveEdge: liveState.liveEdge,
        liveDelay: liveState.liveDelay,
        liveStreamState: liveState.liveStreamState,
        hasDvrSupport: liveState.hasDvrSupport,
        dvrWindowStart: liveState.dvrWindowStart,
        dvrWindowDuration: liveState.dvrWindowDuration,
        lastLiveEdgeUpdate: DateTime.now(),
      ),
    );
  }

  /// M2: Handle drift warning before auto-resync
  void _handleDriftWarning(Duration delay) {
    PlatformMediaLogger.info(
      'Drift detected: ${delay.inSeconds}s behind live edge',
      tag: 'LIVE_DVR',
    );
    PlatformMediaLogger.analytics(
      'live_stream_drift_detected',
      params: {
        'channel': _state.currentChannel?.name,
        'delaySeconds': delay.inSeconds,
      },
    );
  }

  void _handleDriftDetected() {
    // Auto-resync to live edge when drift exceeds threshold
    // Only auto-resync if not paused by user
    if (_state.playbackState == PlaybackState.playing) {
      PlatformMediaLogger.analytics(
        'live_stream_auto_resync',
        params: {
          'channel': _state.currentChannel?.name,
          'delayBeforeResync': _state.liveDelay.inSeconds,
        },
      );
      goLive();
    }
  }

  @override
  Stream<StreamingState> get stateStream => _stateController.stream;

  @override
  StreamingState get currentState => _state;

  @override
  Future<void> initialize() async {
    // Pre-warm video player infrastructure
    _startMetricsCollection();
  }

  /// Returns a widget rendering the current video surface, or null when
  /// nothing is open yet. See [AiroPlaybackEngine.buildView].
  Widget? buildVideoView() => _engine.buildView();

  /// External subtitle opened with the current item, if any. Consumed by the
  /// app-layer caption renderer ([PlayerCaptionOverlay] in feature_iptv).
  AiroPlaybackExternalSubtitle? get activeExternalSubtitle =>
      _activeExternalSubtitle;

  @override
  Future<void> playChannel(IPTVChannel channel) =>
      _playChannel(channel, preserveFailover: false, resetRetryCount: true);

  Future<void> _playChannel(
    IPTVChannel channel, {
    required bool preserveFailover,
    required bool resetRetryCount,
  }) async {
    _cancelAutoRetry();
    if (resetRetryCount) {
      _playbackSessionId++;
      _autoRetryMachine.reset();
      _startup = Stopwatch()..start();
    }
    final session = _playbackSessionId;
    // stop() or a newer playChannel() can land while this one is still
    // opening. Finishing anyway would start audio for a channel the viewer
    // already backed out of.
    bool isAbandoned() => session != _playbackSessionId;
    _loadStartTime = DateTime.now();
    _updateState(
      _state.copyWith(
        currentChannel: channel,
        playbackState: PlaybackState.loading,
        errorMessage: null,
        clearDiagnostic: true,
        clearFailover: !preserveFailover,
        retryCount: resetRetryCount ? 0 : _state.retryCount,
      ),
    );

    if (!preserveFailover || _failoverController == null) {
      _failoverController = AiroMultiSourceFailoverController(
        sources: _failoverSourcesFor(channel),
      )..start(preferredSourceId: _preferredSourceId(channel));
    }

    if (_failoverController!.state.currentSource == null) {
      await _handleError(
        'ad_insertion_unsupported',
        overrideCode: AiroPlaybackDiagnosticCode.adInsertionUnsupported,
      );
      return;
    }

    // F7.1: preserveFailover means this call continues an in-progress
    // session (stall-triggered switch, or retry() advancing to the next
    // source) — the existing collector keeps accumulating. A fresh call
    // starts a new session on the loop's first source below.
    var metricsSessionStarted = preserveFailover;

    // Failover loop: a fatal (non-retry-eligible) open failure advances to
    // the channel's next source instead of landing on the error screen
    // immediately; recoverable failures keep the existing manual-retry
    // behavior (the retry button itself fails over first — see retry()).
    while (true) {
      final source = _failoverController!.state.currentSource!;
      if (!metricsSessionStarted) {
        _beginMetricsSession(channel.id, source.sourceId);
        metricsSessionStarted = true;
      } else {
        _recordMetricsSource(source.sourceId);
      }
      try {
        // Exclusive Watch audio: mix-with-others tiles/previews must not
        // steal video focus from the already-playing instance.
        if (!_mixWithOthers) {
          _audioContext.requestFocus(AudioFocusType.video);
        }

        final externalSubtitles = <AiroPlaybackExternalSubtitle>[
          if (_pendingExternalSubtitle != null &&
              _pendingExternalSubtitleChannelId == channel.id)
            _pendingExternalSubtitle!,
        ];

        final result = await _engine
            .open(
              AiroMediaOpenRequest(
                requestId: '${channel.id}-${_requestCounter++}',
                sourceHandle: source.sourceHandle,
                // Engines don't currently branch on mediaKind — hls is the
                // dominant IPTV format in this codebase and there's no
                // reliable pre-open live/VOD signal on IPTVChannel.
                mediaKind: AiroPlaybackMediaKind.hls,
                externalSubtitles: externalSubtitles,
                mixWithOthers: _mixWithOthers || _isBackgroundAudioMode,
                allowBackgroundPlayback:
                    _isBackgroundAudioMode || channel.isAudioOnly,
                httpHeaders: source.httpHeaders,
              ),
            )
            .timeout(const Duration(seconds: 12));
        if (isAbandoned()) return;

        if (result.error != null) {
          throw _EngineOpenError(result.error!);
        }

        await _engine.setVolume(_state.isMuted ? 0 : _state.volume);
        await _engine.setPlaybackSpeed(1.0);
        if (isAbandoned()) return;
        await _engine.play();
        if (isAbandoned()) return;
        _activeExternalSubtitle = externalSubtitles.isEmpty
            ? null
            : externalSubtitles.first;
        _lastWorkingSourceIdsByChannel[channel.id] = source.sourceId;
        _metricsCollector?.firstFrameRendered();
        _startup = null;
        _autoRetryMachine.onPlaybackRecovered();

        // Calculate load time
        final loadTime = DateTime.now().difference(_loadStartTime!);

        _updateState(
          _state.copyWith(
            playbackState: PlaybackState.playing,
            duration: result.duration ?? Duration.zero,
            tracks: result.tracks,
            selectedTrackIds: result.selectedTrackIds,
            clearFailover: true,
            metrics: StreamingMetrics(
              latency: loadTime,
              networkQuality: _estimateNetworkQuality(loadTime),
              timestamp: DateTime.now(),
            ),
          ),
        );

        _startBufferMonitoring();

        // Report the now-playing channel to the OS media session only after
        // the engine genuinely reached playing — never on the loading state
        // or the error path below.
        _notifyMediaSession(
          (delegate) => delegate.onChannelStarted(
            channelName: channel.name,
            streamUrl: source.sourceHandle.value,
          ),
        );

        // Attach live edge detector for live stream monitoring
        _liveEdgeDetector.attachToEngine(_engine);
        return;
      } catch (e) {
        if (isAbandoned()) return;
        // Release focus on error
        _audioContext.releaseFocus(AudioFocusType.video);
        final engineError = e is _EngineOpenError ? e.engineError : null;
        final diagnostic = _diagnosticFor(e.toString(), engineError);
        if (!diagnostic.retryEligible) {
          final decision = _failoverController!.recordPlaybackError(
            source.sourceId,
          );
          if (decision.shouldSwitch) {
            _updateState(
              _state.copyWith(
                playbackState: PlaybackState.loading,
                errorMessage: null,
                clearDiagnostic: true,
                failover: _failoverProgressFor(decision.state),
              ),
            );
            await _waitBeforeFailover(decision.state.failedSourceIds.length);
            if (isAbandoned()) return;
            continue;
          }
        }
        await _handlePlaybackFailure(e.toString(), engineError: engineError);
        return;
      }
    }
  }

  /// Builds a deterministic per-source list. New artifacts use
  /// [IPTVChannel.streamSources]; legacy artifacts fall back to streamUrl and
  /// qualityUrls.
  List<AiroFailoverSource> _failoverSourcesFor(IPTVChannel channel) {
    if (!enableMultiSourceFailover) {
      final preferredId = _preferredSourceId(channel);
      for (final source in _allFailoverSourcesFor(channel)) {
        if (source.sourceId == preferredId) {
          return [source];
        }
      }
      return _allFailoverSourcesFor(channel).take(1).toList();
    }
    return _allFailoverSourcesFor(channel);
  }

  List<AiroFailoverSource> _allFailoverSourcesFor(IPTVChannel channel) {
    final sources = <AiroFailoverSource>[];
    final seenUrls = <String>{};
    final rankedSources = channel.streamSources.toList()
      ..sort(compareChannelStreamSources);
    for (var index = 0; index < rankedSources.length; index++) {
      final stream = rankedSources[index];
      final url = AiroPlaylistUrlPolicy.playableStreamUrl(stream.url);
      if (url == null) continue;
      if (!seenUrls.add(url)) continue;
      sources.add(
        AiroFailoverSource(
          sourceId: stream.feedId ?? 'stream-$index',
          sourceHandle: AiroPlaybackSourceHandle.direct(url),
          canonicalChannelId: channel.id,
          rank: index,
          health: switch (stream.health) {
            ChannelSourceHealth.available => AiroFailoverSourceHealth.healthy,
            ChannelSourceHealth.restricted => AiroFailoverSourceHealth.degraded,
            ChannelSourceHealth.unchecked => AiroFailoverSourceHealth.unknown,
            ChannelSourceHealth.unavailable => AiroFailoverSourceHealth.failed,
          },
          resolutionHeight: stream.height,
          lastWorkedHere:
              _lastWorkingSourceIdsByChannel[channel.id] ==
              (stream.feedId ?? 'stream-$index'),
          httpHeaders: _httpHeadersFor(
            channel,
            userAgent: stream.userAgent,
            referrer: stream.referrer,
          ),
        ),
      );
    }
    final defaultUrl = AiroPlaylistUrlPolicy.playableStreamUrl(
      channel.streamUrl,
    );
    if (defaultUrl != null && seenUrls.add(defaultUrl)) {
      sources.add(
        AiroFailoverSource(
          sourceId: 'default',
          sourceHandle: AiroPlaybackSourceHandle.direct(defaultUrl),
          canonicalChannelId: channel.id,
          rank: sources.length,
          lastWorkedHere:
              _lastWorkingSourceIdsByChannel[channel.id] == 'default',
          httpHeaders: _httpHeadersFor(channel),
        ),
      );
    }
    final qualityUrls = channel.qualityUrls;
    if (qualityUrls != null) {
      var rank = 1;
      for (final entry in qualityUrls.entries) {
        if (entry.value == channel.streamUrl) continue;
        final url = AiroPlaylistUrlPolicy.playableStreamUrl(entry.value);
        if (url == null) continue;
        if (!seenUrls.add(url)) continue;
        sources.add(
          AiroFailoverSource(
            sourceId: entry.key,
            sourceHandle: AiroPlaybackSourceHandle.direct(url),
            canonicalChannelId: channel.id,
            rank: rank++,
            resolutionHeight: VideoQuality.values
                .asNameMap()[entry.key]
                ?.height,
            lastWorkedHere:
                _lastWorkingSourceIdsByChannel[channel.id] == entry.key,
            httpHeaders: _httpHeadersFor(channel),
          ),
        );
      }
    }
    return sources;
  }

  /// The source [playChannel] should try first: the URL the current quality
  /// preference already resolves to (preserving pre-failover behavior).
  String _preferredSourceId(IPTVChannel channel) {
    final quality = _state.selectedQuality;
    if (quality != VideoQuality.auto) {
      final rankedSources = channel.streamSources.toList()
        ..sort(compareChannelStreamSources);
      for (var index = 0; index < rankedSources.length; index++) {
        final source = rankedSources[index];
        final qualityMatches =
            source.quality?.toLowerCase() == quality.name.toLowerCase() ||
            source.quality?.toLowerCase() == quality.label.toLowerCase() ||
            source.height == quality.height;
        if (qualityMatches) return source.feedId ?? 'stream-$index';
      }
    }
    final qualityUrls = channel.qualityUrls;
    if (quality != VideoQuality.auto &&
        qualityUrls != null &&
        qualityUrls.containsKey(quality.name) &&
        qualityUrls[quality.name] != channel.streamUrl) {
      return quality.name;
    }
    return _lastWorkingSourceIdsByChannel[channel.id] ??
        (channel.streamSources.isEmpty ? 'default' : 'stream-0');
  }

  Future<void> _waitBeforeFailover(int failedSourceCount) async {
    if (_failoverBackoffBase == Duration.zero) return;
    final exponent = (failedSourceCount - 1).clamp(0, 2);
    await Future<void>.delayed(_failoverBackoffBase * (1 << exponent));
  }

  /// 1-based attempt ordinal for the failover toast ("Switching source
  /// 2/3") — derived from how many sources have failed rather than the
  /// controller's internal ranked ordering, so the number matches the
  /// user's mental model of attempts made.
  FailoverProgress _failoverProgressFor(AiroFailoverSessionState state) {
    final attempt = (state.failedSourceIds.length + 1).clamp(
      1,
      state.sourceCount,
    );
    return FailoverProgress(
      currentSource: attempt,
      totalSources: state.sourceCount,
    );
  }

  /// Folds every state emitted by the engine (continuous position/duration/
  /// buffering/error updates — see VideoPlayerAiroPlaybackEngine's
  /// controller listener) into [StreamingState]. Runs for the lifetime of
  /// this service, not just during playChannel — the engine instance itself
  /// doesn't change across channel switches, only what it has open.
  void _onEngineStateUpdate(AiroPlaybackState engineState) {
    if (engineState.error != null) {
      // [playChannel]'s open catch already handles failures that happen
      // while the service is in loading; handling them here too would
      // double-count auto-retry attempts and schedule duplicate timers.
      // With no current channel, playback was stopped and this is the tail of
      // an abandoned open: there is nothing to recover or report.
      if (_state.playbackState != PlaybackState.loading &&
          _state.currentChannel != null) {
        unawaited(
          _handlePlaybackFailure(
            engineState.error!.code.stableId,
            engineError: engineState.error,
          ),
        );
      }
      return;
    }

    _updateState(
      _state.copyWith(
        position: engineState.position,
        duration: engineState.duration ?? _state.duration,
        tracks: engineState.tracks,
        selectedTrackIds: engineState.selectedTrackIds,
        playbackStats: playbackStatsFromEngineState(engineState),
        clearPlaybackStats:
            engineState.phase == AiroPlaybackEnginePhase.idle ||
            engineState.phase == AiroPlaybackEnginePhase.stopped,
        playbackState: _keepsOwnPlaybackState(engineState.phase)
            ? _state.playbackState
            : _mapEnginePhase(engineState.phase) ?? _state.playbackState,
      ),
    );
  }

  /// Whether the service's own state outranks what the engine just reported.
  bool _keepsOwnPlaybackState(AiroPlaybackEnginePhase phase) {
    // A late engine event must not report playback after a stop().
    if (_state.currentChannel == null) return true;
    // Recovery stops the engine itself. That "stopped" must not wipe the error,
    // or the wait before a retry, that the viewer is being shown.
    return _state.playbackState == PlaybackState.error ||
        (_state.playbackState == PlaybackState.loading &&
            phase == AiroPlaybackEnginePhase.stopped);
  }

  PlaybackState? _mapEnginePhase(AiroPlaybackEnginePhase phase) {
    switch (phase) {
      case AiroPlaybackEnginePhase.playing:
        return PlaybackState.playing;
      case AiroPlaybackEnginePhase.paused:
        return PlaybackState.paused;
      case AiroPlaybackEnginePhase.buffering:
        return PlaybackState.buffering;
      case AiroPlaybackEnginePhase.stopped:
        return PlaybackState.idle;
      case AiroPlaybackEnginePhase.idle:
      case AiroPlaybackEnginePhase.opening:
      case AiroPlaybackEnginePhase.open:
      case AiroPlaybackEnginePhase.seeking:
      case AiroPlaybackEnginePhase.ended:
      case AiroPlaybackEnginePhase.failed:
      case AiroPlaybackEnginePhase.unavailable:
        return null;
    }
  }

  void _startBufferMonitoring() {
    _bufferMonitor?.cancel();
    _bufferingSince = null;
    _bufferMonitor = Timer.periodic(const Duration(seconds: 1), (_) {
      final engineState = _engine.currentState;
      final position = engineState.position;

      Duration bufferedAhead = Duration.zero;
      for (final range in engineState.bufferedRanges) {
        if (range.start <= position && range.end > position) {
          bufferedAhead = range.end - position;
          break;
        }
      }

      final bufferHealth =
          (bufferedAhead.inSeconds /
                  _config.targetBufferDuration.inSeconds *
                  100)
              .clamp(0, 100)
              .toInt();

      final isBuffering =
          engineState.phase == AiroPlaybackEnginePhase.buffering;

      _updateState(
        _state.copyWith(
          bufferStatus: BufferStatus(
            bufferedAhead: bufferedAhead,
            bufferHealth: bufferHealth,
            isBuffering: isBuffering,
          ),
        ),
      );

      _trackStall(isBuffering);
    });
  }

  /// Reports sustained buffering to the already-built, already-wired-for-
  /// open-time-errors `AiroMultiSourceFailoverController` -- the stall
  /// half of its trigger surface (`recordBuffering`) was previously never
  /// called. A transient buffering blip that clears on its own never
  /// reaches the controller at all; only a continuous stall does.
  void _trackStall(bool isBuffering) {
    if (!isBuffering) {
      if (_bufferingSince != null) _metricsCollector?.stallEnded();
      _bufferingSince = null;
      return;
    }
    final since = _bufferingSince;
    if (since == null) {
      _bufferingSince = DateTime.now();
      _metricsCollector?.stallStarted();
      return;
    }
    if (_isHandlingStall) return;

    final controller = _failoverController;
    final currentSourceId = controller?.state.currentSourceId;
    final channel = _state.currentChannel;
    if (controller == null || currentSourceId == null || channel == null) {
      return;
    }

    final decision = controller.recordBuffering(
      sourceId: currentSourceId,
      duration: DateTime.now().difference(since),
    );
    unawaited(_handleStallDecision(decision, channel));
  }

  Future<void> _handleStallDecision(
    AiroFailoverDecision decision,
    IPTVChannel channel,
  ) async {
    switch (decision.code) {
      case AiroFailoverDecisionCode.ignored:
        return;
      case AiroFailoverDecisionCode.switched:
        _isHandlingStall = true;
        _updateState(
          _state.copyWith(failover: _failoverProgressFor(decision.state)),
        );
        try {
          await _playChannel(
            channel,
            preserveFailover: true,
            resetRetryCount: false,
          );
        } finally {
          _isHandlingStall = false;
        }
      case AiroFailoverDecisionCode.exhausted:
        _isHandlingStall = true;
        try {
          await _handleError('Playback stalled on every available source.');
        } finally {
          _isHandlingStall = false;
        }
    }
  }

  void _startMetricsCollection() {
    _metricsTimer?.cancel();
    _metricsTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_state.isPlaying) {
        _updateState(
          _state.copyWith(
            metrics: StreamingMetrics(
              currentBitrate: _estimateBitrate(),
              networkQuality:
                  _state.metrics?.networkQuality ?? NetworkQuality.good,
              timestamp: DateTime.now(),
            ),
          ),
        );
        if (!_diagnosticsPollInFlight) {
          _diagnosticsPollInFlight = true;
          try {
            await _engine.diagnostics();
          } on Object {
            // Diagnostics are optional and never affect playback.
          } finally {
            _diagnosticsPollInFlight = false;
          }
        }
      }
    });
  }

  int _estimateBitrate() {
    switch (_state.currentQuality) {
      case VideoQuality.ultraHd:
        return 15000;
      case VideoQuality.fullHd:
        return 5000;
      case VideoQuality.high:
        return 2500;
      case VideoQuality.medium:
        return 1000;
      case VideoQuality.low:
        return 500;
      case VideoQuality.auto:
        return 2000;
    }
  }

  NetworkQuality _estimateNetworkQuality(Duration loadTime) {
    if (loadTime.inMilliseconds < 1000) return NetworkQuality.excellent;
    if (loadTime.inMilliseconds < 2000) return NetworkQuality.good;
    if (loadTime.inMilliseconds < 4000) return NetworkQuality.fair;
    return NetworkQuality.poor;
  }

  /// Flag to prevent duplicate error handling
  bool _isHandlingError = false;

  /// When the current buffering episode started, or `null` when not
  /// currently buffering. Reset whenever `_startBufferMonitoring` (re)starts
  /// so a fresh source (post-failover, post-retry) begins a fresh episode.
  DateTime? _bufferingSince;

  /// Prevents the 1s buffer-monitor tick from calling `recordBuffering`
  /// again while a stall-triggered source switch/error is already in
  /// flight -- mirrors [_isHandlingError]'s reentrancy guard.
  bool _isHandlingStall = false;

  /// F7.1 QoE metrics for the in-progress session. Lives for one logical
  /// session: created on a fresh [playChannel], survives failover source
  /// switches within that session, and is finalized (summary emitted, then
  /// cleared) on stop, terminal error, or the next fresh [playChannel].
  StreamingSessionMetricsCollector? _metricsCollector;
  String? _metricsActiveSourceId;

  /// Network key is not yet derived from a live connectivity/BSSID reading
  /// (that provider lands with the cast/failover phases) -- constant
  /// placeholder keeps every session's telemetry consistently keyed rather
  /// than half-populated.
  static const String _placeholderNetworkKey = 'wifi:unknown';

  void _beginMetricsSession(String channelId, String sourceId) {
    _finalizeMetricsSession();
    _metricsActiveSourceId = sourceId;
    _metricsCollector = StreamingSessionMetricsCollector(
      sessionId: '$channelId-${DateTime.now().microsecondsSinceEpoch}',
      activeSourceId: sourceId,
      networkKey: _placeholderNetworkKey,
    )..sessionStarted();
    PlatformMediaLogger.analytics(
      'streaming_session_started',
      params: {'network_key': _placeholderNetworkKey},
    );
  }

  void _recordMetricsSource(String sourceId) {
    final collector = _metricsCollector;
    if (collector == null) return;
    if (_metricsActiveSourceId != sourceId) {
      collector.sourceSwitched(sourceId);
      _metricsActiveSourceId = sourceId;
    }
  }

  void _finalizeMetricsSession() {
    final collector = _metricsCollector;
    _metricsCollector = null;
    _metricsActiveSourceId = null;
    if (collector == null) return;
    final summary = collector.sessionStopped();
    PlatformMediaLogger.analytics(
      'streaming_session_summary',
      params: summary.toAnalyticsEvent().params,
    );
  }

  /// Maps a failure to its structured diagnostic. Shared by the playChannel
  /// failover loop (which needs `retryEligible` to decide whether to
  /// advance to the next source) and [_handleError] (which renders it).
  AiroPlaybackDiagnostic _diagnosticFor(
    String message,
    AiroPlaybackError? engineError, {
    AiroPlaybackDiagnosticCode? overrideCode,
  }) {
    if (overrideCode != null) {
      return const AiroPlaybackDiagnosticMapper().map(
        AiroPlaybackFailureEvent(overrideCode: overrideCode),
      );
    }
    return engineError != null
        ? const AiroPlaybackDiagnosticMapper().map(
            AiroPlaybackFailureEvent(
              engineError: engineError,
              httpStatusCode: engineError.httpStatusCode,
            ),
          )
        : mapStreamingErrorToDiagnostic(message);
  }

  void _cancelAutoRetry() {
    _autoRetryTimer?.cancel();
    _autoRetryTimer = null;
  }

  Future<void> _handlePlaybackFailure(
    String message, {
    AiroPlaybackError? engineError,
    AiroPlaybackDiagnosticCode? overrideCode,
  }) async {
    if (_recoveryInFlight) return;
    _recoveryInFlight = true;
    try {
      final diagnostic = _diagnosticFor(
        message,
        engineError,
        overrideCode: overrideCode,
      );
      final decision = _autoRetryMachine.onFailure(diagnostic);
      final startup = _startup;
      final action =
          decision.action == AiroPlaybackRetryAction.retry &&
              startup != null &&
              startup.elapsed >= _startupBudget
          ? AiroPlaybackRetryAction.giveUp
          : decision.action;
      switch (action) {
        case AiroPlaybackRetryAction.retry:
          await _engine.stop();
          _bufferMonitor?.cancel();
          _audioContext.releaseFocus(AudioFocusType.video);
          _liveEdgeDetector.detach();
          _updateState(
            _state.copyWith(
              playbackState: PlaybackState.loading,
              errorMessage: null,
              diagnostic: decision.diagnostic,
              retryCount: decision.attempt,
              clearFailover: true,
            ),
          );
          final session = _playbackSessionId;
          final delay = decision.delay ?? Duration.zero;
          _cancelAutoRetry();
          _autoRetryTimer = Timer(delay, () {
            unawaited(_runScheduledAutoRetry(session));
          });
        case AiroPlaybackRetryAction.giveUp:
          await _handleError(
            message,
            engineError: engineError,
            overrideCode: overrideCode,
            terminalDiagnostic: AiroPlaybackDiagnostic(
              code: decision.diagnostic.code,
              severity: decision.diagnostic.severity,
              retryEligible: false,
              userMessage: _deadStreamTerminalMessage,
              technicalDetail: decision.diagnostic.technicalDetail,
            ),
          );
        case AiroPlaybackRetryAction.stop:
          await _handleError(
            message,
            engineError: engineError,
            overrideCode: overrideCode,
            terminalDiagnostic: AiroPlaybackDiagnostic(
              code: decision.diagnostic.code,
              severity: decision.diagnostic.severity,
              retryEligible: false,
              userMessage: decision.diagnostic.userMessage,
              technicalDetail: decision.diagnostic.technicalDetail,
            ),
          );
      }
    } finally {
      _recoveryInFlight = false;
    }
  }

  Future<void> _runScheduledAutoRetry(int sessionId) async {
    if (sessionId != _playbackSessionId) return;
    final channel = _state.currentChannel;
    if (channel == null) return;
    await _playChannel(channel, preserveFailover: true, resetRetryCount: false);
  }

  Future<void> _handleError(
    String message, {
    AiroPlaybackError? engineError,
    AiroPlaybackDiagnosticCode? overrideCode,
    AiroPlaybackDiagnostic? terminalDiagnostic,
  }) async {
    if (_isHandlingError || _state.playbackState == PlaybackState.error) {
      return;
    }
    _isHandlingError = true;

    final newRetryCount = _state.retryCount + 1;

    final retriesExhausted = newRetryCount > _config.maxRetries;

    // CV-001: structured, user-safe diagnostic alongside the legacy
    // errorMessage. UI prefers this when present; retry stays manual here
    // (see comment below) — this call is additive, not a behavior change.
    //
    // CV-016: failures that originate from the airo-playback-engine carry a
    // typed AiroPlaybackErrorCode. Map that directly via
    // AiroPlaybackDiagnosticMapper (already exhaustive over every engine
    // error code — see playback_recovery_models.dart) instead of
    // round-tripping its stableId through mapStreamingErrorToDiagnostic,
    // which was built to pattern-match raw `video_player` exception
    // strings and only recognizes a handful of substrings/regexes. Without
    // this, every engine code except codec_unsupported (which happens to
    // match the 'codec' substring check) fell through to a generic
    // `unknown` diagnostic.
    final diagnostic =
        terminalDiagnostic ??
        _diagnosticFor(message, engineError, overrideCode: overrideCode);
    final keepDiagnosticCopy =
        diagnostic.code == AiroPlaybackDiagnosticCode.adInsertionUnsupported;
    final userMessage = keepDiagnosticCopy
        ? diagnostic.userMessage
        : retriesExhausted
        ? _deadStreamTerminalMessage
        : 'Playback failed: $message';
    final resolvedDiagnostic = retriesExhausted && !keepDiagnosticCopy
        ? AiroPlaybackDiagnostic(
            code: diagnostic.code,
            severity: diagnostic.severity,
            retryEligible: false,
            userMessage: userMessage,
            technicalDetail: diagnostic.technicalDetail,
          )
        : diagnostic;
    _updateState(
      _state.copyWith(
        playbackState: PlaybackState.error,
        errorMessage: userMessage,
        diagnostic: resolvedDiagnostic,
        clearFailover: true,
        retryCount: newRetryCount,
        lastError: DateTime.now(),
      ),
    );

    _cancelAutoRetry();
    await _engine.stop();
    _bufferMonitor?.cancel();
    _audioContext.releaseFocus(AudioFocusType.video);
    _liveEdgeDetector.detach();

    _isHandlingError = false;
  }

  @override
  Future<void> pause() async {
    await _engine.pause();
    _audioContext.releaseFocus(AudioFocusType.video);
    _updateState(_state.copyWith(playbackState: PlaybackState.paused));
    _notifyMediaSession((delegate) => delegate.onPlaybackPaused());
  }

  @override
  Future<void> resume() async {
    final session = _playbackSessionId;
    _audioContext.requestFocus(AudioFocusType.video);
    await _engine.play();
    if (session != _playbackSessionId) return;
    _updateState(_state.copyWith(playbackState: PlaybackState.playing));
    _notifyMediaSession((delegate) => delegate.onPlaybackResumed());
  }

  @override
  Future<void> stop() async {
    final session = ++_playbackSessionId;
    _cancelAutoRetry();
    _autoRetryMachine.reset();
    _bufferMonitor?.cancel();
    _audioContext.releaseFocus(AudioFocusType.video);
    _liveEdgeDetector.detach();
    await _engine.stop();
    // A channel started while the engine was stopping owns the state now.
    if (session != _playbackSessionId) return;
    _activeExternalSubtitle = null;
    _finalizeMetricsSession();
    _updateState(StreamingState());
    _notifyMediaSession((delegate) => delegate.onPlaybackStopped());
  }

  @override
  Future<void> seek(Duration position) async {
    _liveEdgeDetector.notifyUserSeek();

    var clampedPosition = position;
    if (_state.isLiveStream && _state.hasDvrSupport) {
      final dvrStart = _state.dvrWindowStart ?? Duration.zero;
      final liveEdge =
          _state.liveEdge ?? _engine.currentState.duration ?? Duration.zero;

      if (position < dvrStart) {
        clampedPosition = dvrStart;
        PlatformMediaLogger.info(
          'Seek clamped to DVR start: ${dvrStart.inSeconds}s',
          tag: 'LIVE_DVR',
        );
      } else if (position > liveEdge) {
        clampedPosition = liveEdge;
        PlatformMediaLogger.info(
          'Seek clamped to live edge: ${liveEdge.inSeconds}s',
          tag: 'LIVE_DVR',
        );
      }
    }

    await _engine.seek(clampedPosition);
    _updateState(_state.copyWith(position: clampedPosition));

    if (_state.isLiveStream) {
      PlatformMediaLogger.analytics(
        'live_stream_seek',
        params: {
          'channel': _state.currentChannel?.name,
          'seekTo': clampedPosition.inSeconds,
          'wasClamped': clampedPosition != position,
          'delay': _state.liveDelay.inSeconds,
        },
      );
    }
  }

  @override
  Future<void> goLive() async {
    if (!_state.isLiveStream) return;

    _liveEdgeDetector.resetDriftState();

    final liveEdge = _state.liveEdge;
    if (liveEdge == null || liveEdge == Duration.zero) {
      final duration = _engine.currentState.duration;
      if (duration != null && duration > Duration.zero) {
        await _engine.seek(duration);
      }
      return;
    }

    await _engine.seek(liveEdge);
    _updateState(
      _state.copyWith(
        liveStreamState: LiveStreamState.live,
        liveDelay: Duration.zero,
      ),
    );

    PlatformMediaLogger.analytics(
      'go_live_tapped',
      params: {
        'channel': _state.currentChannel?.name,
        'previousDelay': _state.liveDelay.inSeconds,
      },
    );
  }

  @override
  Future<void> setVolume(double volume) async {
    final clampedVolume = volume.clamp(0.0, 1.0);
    await _engine.setVolume(_state.isMuted ? 0 : clampedVolume);
    _updateState(_state.copyWith(volume: clampedVolume));
  }

  @override
  Future<void> toggleMute() async {
    final newMuted = !_state.isMuted;
    await _engine.setVolume(newMuted ? 0 : _state.volume);
    _updateState(_state.copyWith(isMuted: newMuted));
  }

  AiroSpatialAudioMode get spatialAudioMode => _engine.spatialAudioMode;

  Future<AiroSpatialAudioTapStatus> querySpatialAudioTap() =>
      _engine.querySpatialAudioTap();

  Future<void> setSpatialAudioMode(AiroSpatialAudioMode mode) async {
    await _engine.setSpatialAudioMode(mode);
  }

  @override
  Future<void> setQuality(VideoQuality quality) async {
    if (quality == _state.selectedQuality) return;

    _updateState(_state.copyWith(selectedQuality: quality));

    if (_state.currentChannel != null && _state.isPlaying) {
      final position = _state.position;
      await playChannel(_state.currentChannel!);
      await seek(position);
    }
  }

  @override
  Future<void> retry() async {
    final channel = _state.currentChannel;
    if (channel == null) return;
    // Retry stays fully manual/user-triggered (see _handleError's comment
    // on that deliberate choice) -- this only rate-limits how fast a tap
    // can resubmit, using the same StreamingConfig.retryDelay that was
    // previously unread anywhere. A mid-flight retry (playbackState still
    // loading) or one within retryDelay of the last failure is a no-op,
    // not a queued/duplicate attempt.
    if (_state.playbackState == PlaybackState.loading) return;
    final lastError = _state.lastError;
    if (lastError != null &&
        DateTime.now().difference(lastError) < _config.retryDelay) {
      return;
    }
    _isHandlingError = false;
    _autoRetryMachine.reset();

    // Fail over before resubmitting: if the failed channel has an untried
    // alternate source, "Try Again" advances to it rather than replaying
    /// the URL that just failed (rc.3 dead-stream UX).
    final controller = _failoverController;
    final currentSourceId = controller?.state.currentSourceId;
    if (controller != null &&
        currentSourceId != null &&
        controller.state.sourceCount > 1) {
      final decision = controller.recordPlaybackError(currentSourceId);
      if (decision.shouldSwitch) {
        _updateState(
          _state.copyWith(failover: _failoverProgressFor(decision.state)),
        );
        await _playChannel(
          channel,
          preserveFailover: true,
          resetRetryCount: false,
        );
        return;
      }
    }

    await _playChannel(
      channel,
      preserveFailover: false,
      resetRetryCount: false,
    );
  }

  @override
  Future<void> setBackgroundAudioMode(bool enabled) async {
    _isBackgroundAudioMode = enabled;
    if (_state.currentChannel != null && _state.isPlaying) {
      await playChannel(_state.currentChannel!);
    }
  }

  /// Selects a track (audio, subtitle, or video) by id. No-op if the id
  /// isn't in the current [StreamingState.tracks] catalog — matches
  /// [AiroPlaybackEngine.selectTrack]'s typed-failure contract, silently
  /// absorbed here since there's nothing actionable for the caller to do
  /// with a typed error at this layer (the UI only offers ids that are
  /// already in the catalog).
  Future<void> selectTrack({
    required AiroPlaybackTrackKind kind,
    required String trackId,
  }) async {
    final result = await _engine.selectTrack(kind: kind, trackId: trackId);
    if (result.error != null) return;
    _updateState(_state.copyWith(selectedTrackIds: result.selectedTrackIds));
  }

  @override
  Future<void> clearTrackSelection(AiroPlaybackTrackKind kind) async {
    final result = await _engine.clearTrackSelection(kind);
    if (result.error != null) return;
    _updateState(_state.copyWith(selectedTrackIds: result.selectedTrackIds));
  }

  /// Stores an external subtitle to include on the next [playChannel] open
  /// request *for [channelId]*. Engines don't support attaching a subtitle
  /// to an already-open source, so this doesn't take effect until the next
  /// open — callers should re-trigger playback (e.g. call [playChannel]
  /// again) if they want it to apply immediately.
  ///
  /// Scoped by [channelId] so the subtitle only projects onto the item it
  /// was attached for: a subsequent [playChannel] call for a *different*
  /// channel/item id won't pick it up. A same-id re-open (e.g. [setQuality]
  /// re-invoking [playChannel] for the same channel) still re-applies it.
  void attachExternalSubtitle(
    String channelId,
    AiroPlaybackExternalSubtitle subtitle,
  ) {
    _pendingExternalSubtitleChannelId = channelId;
    _pendingExternalSubtitle = subtitle;
  }

  void _updateState(StreamingState newState) {
    _state = newState;
    _stateController.add(_state);
  }

  /// Mirrors the header names the availability probe sends
  /// (`ChannelAutoScanController._toProbeRequest`). The probe and the player
  /// must agree: if only the probe sends them, a provider that requires a
  /// `User-Agent` reports the channel reachable and then refuses playback.
  Map<String, String> _httpHeadersFor(
    IPTVChannel channel, {
    String? userAgent,
    String? referrer,
  }) {
    return {
      'User-Agent': ?(userAgent ?? channel.headers?.userAgent),
      'Referer': ?(referrer ?? channel.headers?.referrer),
    };
  }

  @override
  Future<void> dispose() async {
    _playbackSessionId++;
    _cancelAutoRetry();
    _bufferMonitor?.cancel();
    _metricsTimer?.cancel();
    _finalizeMetricsSession();
    _liveEdgeDetector.dispose();
    _audioContext.releaseFocus(AudioFocusType.video);
    await _engineSubscription?.cancel();
    await _engine.dispose();
    await _stateController.close();
  }
}

/// Projects only facts explicitly reported by the active playback engine.
///
/// The legacy [StreamingMetrics.currentBitrate] is a quality-preset estimate
/// and is intentionally excluded from this projection.
AiroPlaybackStats? playbackStatsFromEngineState(AiroPlaybackState engineState) {
  if (engineState.phase == AiroPlaybackEnginePhase.idle ||
      engineState.phase == AiroPlaybackEnginePhase.stopped ||
      engineState.phase == AiroPlaybackEnginePhase.unavailable) {
    return null;
  }
  final quality = engineState.qualityOptions
      .where((option) => option.id == engineState.selectedQualityId)
      .firstOrNull;
  final stats = AiroPlaybackStats(
    codec: engineState.diagnostics?.codecName,
    width: engineState.diagnostics?.videoWidth ?? quality?.width,
    height: engineState.diagnostics?.videoHeight ?? quality?.height,
    bitrateKbps: quality?.bitrateKbps,
    framesPerSecond: engineState.diagnostics?.framesPerSecond,
    droppedFrames: engineState.diagnostics?.droppedFrames,
    audioCodec: engineState.diagnostics?.audioCodecName,
    audioBitrateKbps: engineState.diagnostics?.audioBitrateKbps,
    audioChannels: engineState.diagnostics?.audioChannels,
    cacheDuration:
        engineState.diagnostics?.bufferedPosition ??
        bufferedAheadOf(engineState.position, engineState.bufferedRanges),
    failoverSuggested: engineState.diagnostics?.failoverSuggested ?? false,
  );
  return stats.hasValues ? stats : null;
}

/// How much media is buffered past [position], from the engine's buffered
/// ranges. ExoPlayer (the video_player backend) reports ranges but no
/// buffer duration, so this is the shipped Play build's buffer level (#2162).
/// Null when no range covers [position].
Duration? bufferedAheadOf(
  Duration position,
  List<AiroPlaybackBufferedRange> ranges,
) {
  // A little slack: ranges can start a few ms after the reported position.
  const tolerance = Duration(milliseconds: 500);
  for (final range in ranges) {
    if (range.start - tolerance <= position && position <= range.end) {
      final ahead = range.end - position;
      return ahead.isNegative ? Duration.zero : ahead;
    }
  }
  return null;
}

class _EngineOpenError implements Exception {
  _EngineOpenError(this.engineError) : code = engineError.code.stableId;
  final String code;

  /// The typed engine error this was raised from, kept alongside [code] so
  /// the catch site in [VideoPlayerStreamingService.playChannel] can map it
  /// precisely instead of re-parsing [toString()] (see CV-016 diagnostic
  /// fidelity fix in `_handleError`). Carries any HTTP status the engine
  /// extracted so the diagnostic mapper can blame the real cause.
  final AiroPlaybackError engineError;
  @override
  String toString() => code;
}
