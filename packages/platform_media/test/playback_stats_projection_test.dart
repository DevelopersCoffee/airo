import 'package:flutter_test/flutter_test.dart';
import 'package:platform_media/platform_media.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  test('projects only engine-reported codec and selected quality facts', () {
    final state = AiroPlaybackState(
      backendKind: AiroPlaybackBackendKind.videoPlayer,
      phase: AiroPlaybackEnginePhase.playing,
      selectedQualityId: '1080p',
      diagnostics: AiroPlaybackDiagnostics(
        backendId: 'video_player',
        codecName: 'h264',
      ),
      qualityOptions: const [
        AiroPlaybackQualityOption(
          id: '720p',
          label: '720p',
          width: 1280,
          height: 720,
          bitrateKbps: 2500,
        ),
        AiroPlaybackQualityOption(
          id: '1080p',
          label: '1080p',
          width: 1920,
          height: 1080,
          bitrateKbps: 5000,
        ),
      ],
    );

    expect(
      playbackStatsFromEngineState(state),
      const AiroPlaybackStats(
        codec: 'h264',
        width: 1920,
        height: 1080,
        bitrateKbps: 5000,
      ),
    );
  });

  test('does not invent values when the engine omits diagnostics', () {
    final state = AiroPlaybackState(
      backendKind: AiroPlaybackBackendKind.videoPlayer,
      phase: AiroPlaybackEnginePhase.playing,
    );

    expect(playbackStatsFromEngineState(state), isNull);
  });

  test('idle and stopped engines clear playback stats', () {
    for (final phase in [
      AiroPlaybackEnginePhase.idle,
      AiroPlaybackEnginePhase.stopped,
      AiroPlaybackEnginePhase.unavailable,
    ]) {
      final state = AiroPlaybackState(
        backendKind: AiroPlaybackBackendKind.videoPlayer,
        phase: phase,
        diagnostics: AiroPlaybackDiagnostics(
          backendId: 'video_player',
          codecName: 'h264',
        ),
      );

      expect(playbackStatsFromEngineState(state), isNull);
    }
  });

  group('buffer ahead (#2162)', () {
    test('projects buffer ahead from ExoPlayer buffered ranges', () {
      final state = AiroPlaybackState(
        backendKind: AiroPlaybackBackendKind.videoPlayer,
        phase: AiroPlaybackEnginePhase.playing,
        position: const Duration(seconds: 30),
        bufferedRanges: const [
          AiroPlaybackBufferedRange(
            start: Duration(seconds: 20),
            end: Duration(seconds: 42, milliseconds: 500),
          ),
        ],
      );

      expect(
        playbackStatsFromEngineState(state)?.cacheDuration,
        const Duration(seconds: 12, milliseconds: 500),
      );
    });

    test('an engine-reported buffer wins over buffered ranges', () {
      final state = AiroPlaybackState(
        backendKind: AiroPlaybackBackendKind.mpv,
        phase: AiroPlaybackEnginePhase.playing,
        position: const Duration(seconds: 30),
        diagnostics: AiroPlaybackDiagnostics(
          backendId: 'mpv',
          bufferedPosition: Duration(seconds: 4),
        ),
        bufferedRanges: const [
          AiroPlaybackBufferedRange(
            start: Duration(seconds: 20),
            end: Duration(seconds: 60),
          ),
        ],
      );

      expect(
        playbackStatsFromEngineState(state)?.cacheDuration,
        const Duration(seconds: 4),
      );
    });

    test('no range covering the position reports no buffer', () {
      expect(
        bufferedAheadOf(const Duration(seconds: 30), const [
          AiroPlaybackBufferedRange(
            start: Duration(seconds: 40),
            end: Duration(seconds: 50),
          ),
        ]),
        isNull,
      );
      expect(bufferedAheadOf(Duration.zero, const []), isNull);
    });

    test('a range starting just after the position still counts', () {
      expect(
        bufferedAheadOf(const Duration(milliseconds: 9800), const [
          AiroPlaybackBufferedRange(
            start: Duration(seconds: 10),
            end: Duration(seconds: 15),
          ),
        ]),
        const Duration(milliseconds: 5200),
      );
    });
  });
}
