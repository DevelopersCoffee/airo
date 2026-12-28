import 'package:flutter_test/flutter_test.dart';
import 'package:platform_player/platform_player.dart';

void main() {
  const classifier = AiroPlaybackErrorClassifier();

  group('AiroPlaybackErrorClassifier', () {
    test('maps HttpDataSourceException without status to source cause', () {
      const raw =
          'ExoPlaybackException: Source error '
          'HttpDataSourceException: Unable to connect';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('stream'));
      expect(explanation.message.toLowerCase(), isNot(contains('provider')));
      expect(explanation.message, isNot(contains('(playlist/source)')));
      expect(explanation.rawError, raw);
    });

    test('maps TimeoutException / timeout text to network cause', () {
      final explanation = classifier.classify(
        rawError: 'TimeoutException after 0:00:15.000000: Future not completed',
      );

      expect(explanation.cause, AiroPlaybackErrorCause.network);
      expect(explanation.message.toLowerCase(), contains('network'));
      expect(explanation.message, isNot(contains('(network)')));
      expect(explanation.rawError, contains('TimeoutException'));
    });

    test('maps SocketException to network cause', () {
      const raw = 'SocketException: Connection timed out (OS Error: Timed out)';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.network);
      expect(explanation.message.toLowerCase(), contains('network'));
      expect(explanation.rawError, raw);
    });

    test('maps HTTP 403 to source (playlist/stream URL)', () {
      final explanation = classifier.classify(
        rawError:
            'HttpDataSource\$InvalidResponseCodeException: Response code: 403',
        httpStatusCode: 403,
      );

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('stream'));
      expect(explanation.message.toLowerCase(), isNot(contains('provider')));
      expect(explanation.message, isNot(contains('(playlist/source)')));
      expect(explanation.rawError, contains('403'));
    });

    test('maps HTTP 404 to source (playlist/stream URL)', () {
      final explanation = classifier.classify(
        rawError: 'source error: Response code: 404',
        httpStatusCode: 404,
      );

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('playlist'));
      expect(explanation.rawError, contains('404'));
    });

    test('maps HTTP 410 to source (playlist/stream URL)', () {
      final explanation = classifier.classify(
        rawError: 'InvalidResponseCodeException: Response code: 410',
        httpStatusCode: 410,
      );

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('stream'));
      expect(explanation.rawError, contains('410'));
    });

    test('maps cleartext HTTP blocked to source cause', () {
      const raw =
          'Cleartext HTTP traffic not permitted: http://example.com/live.ts';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('http'));
      expect(
        explanation.rawError,
        'Cleartext HTTP traffic not permitted: '
        'http://example.com/…',
      );
      expect(explanation.rawError, isNot(contains('live.ts')));
    });

    test('maps MediaCodec / decoder init failure to device cause', () {
      const raw =
          'MediaCodecVideoRenderer error, Decoder init failed: '
          'OMX.google.h264.decoder';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.device);
      expect(explanation.message.toLowerCase(), contains('device'));
      expect(explanation.message, isNot(contains('(device)')));
      expect(explanation.rawError, raw);
    });

    test('maps unsupported format to device cause', () {
      const raw = 'Player error: unsupported format / codec not supported';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.device);
      expect(explanation.message.toLowerCase(), contains('format'));
      expect(explanation.rawError, raw);
    });

    test('maps typed decoderFailed engine error to device cause', () {
      final explanation = classifier.classify(
        engineError: const AiroPlaybackError(
          code: AiroPlaybackErrorCode.decoderFailed,
        ),
        rawError: 'engine open failed',
      );

      expect(explanation.cause, AiroPlaybackErrorCause.device);
      expect(explanation.rawError, 'engine open failed');
    });

    test('falls back to unknown while preserving the raw string', () {
      const raw = 'mysterious platform failure xyz';
      final explanation = classifier.classify(rawError: raw);

      expect(explanation.cause, AiroPlaybackErrorCause.unknown);
      expect(explanation.message, isNotEmpty);
      expect(explanation.message.toLowerCase(), isNot(contains('provider')));
      expect(explanation.message, isNot(contains('(unknown)')));
      expect(explanation.rawError, raw);
    });

    test('prefers explicit HTTP status over ambiguous raw text', () {
      final explanation = classifier.classify(
        rawError: 'HttpDataSourceException: Unable to connect',
        httpStatusCode: 404,
      );

      expect(explanation.cause, AiroPlaybackErrorCause.source);
      expect(explanation.message.toLowerCase(), contains('playlist'));
    });

    test('does not treat frame counts like 540 as an HTTP status', () {
      final explanation = classifier.classify(
        rawError: 'decoded 540 frames before stall',
      );

      expect(explanation.cause, AiroPlaybackErrorCause.unknown);
      expect(explanation.message.toLowerCase(), isNot(contains('server')));
    });

    test('causeLabel names playlist/source, network, or device', () {
      expect(
        classifier.classify(httpStatusCode: 404).causeLabel,
        'playlist/source',
      );
      expect(
        classifier.classify(rawError: 'SocketException: failed').causeLabel,
        'network',
      );
      expect(
        classifier
            .classify(rawError: 'MediaCodec decoder init failed')
            .causeLabel,
        'device',
      );
      expect(classifier.classify(rawError: '???').causeLabel, 'unknown');
    });

    group('rawError URL redaction', () {
      test('strips userinfo from user:pass@ URLs', () {
        final explanation = classifier.classify(
          rawError:
              'Failed: http://alice:s3cret@cdn.example.com/stream/index.m3u8',
        );

        expect(explanation.rawError, contains('http://cdn.example.com/…'));
        expect(explanation.rawError, isNot(contains('alice')));
        expect(explanation.rawError, isNot(contains('s3cret')));
        expect(explanation.rawError, isNot(contains('index.m3u8')));
      });

      test('strips Xtream /live/user/pass/ path credentials', () {
        final explanation = classifier.classify(
          rawError:
              'HttpDataSourceException: '
              'https://iptv.example.com:8080/live/myuser/mypass/123.ts',
        );

        expect(
          explanation.rawError,
          contains('https://iptv.example.com:8080/…'),
        );
        expect(explanation.rawError, isNot(contains('myuser')));
        expect(explanation.rawError, isNot(contains('mypass')));
        expect(explanation.rawError, isNot(contains('123.ts')));
        expect(explanation.rawError, isNot(contains('/live/')));
      });

      test('strips token query parameters', () {
        final explanation = classifier.classify(
          rawError:
              'Source error loading '
              'https://cdn.example.com/play.m3u8?token=abc123&password=x',
        );

        expect(explanation.rawError, contains('https://cdn.example.com/…'));
        expect(explanation.rawError, isNot(contains('token')));
        expect(explanation.rawError, isNot(contains('abc123')));
        expect(explanation.rawError, isNot(contains('password')));
        expect(explanation.rawError, isNot(contains('play.m3u8')));
      });
    });
  });
}
