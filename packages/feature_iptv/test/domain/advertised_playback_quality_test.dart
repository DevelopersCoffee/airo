import 'package:feature_iptv/domain/advertised_playback_quality.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseAdvertisedQuality', () {
    test('matches 4K / UHD / FHD / 1080p / HD / 720p name tokens', () {
      expect(parseAdvertisedQuality(name: 'BBC One 4K')?.label, '4K');
      expect(parseAdvertisedQuality(name: 'Sports UHD')?.label, '4K');
      expect(parseAdvertisedQuality(name: 'News FHD')?.label, '1080p');
      expect(parseAdvertisedQuality(name: 'Movie 1080p')?.label, '1080p');
      expect(parseAdvertisedQuality(name: 'Local HD')?.label, 'HD');
      expect(parseAdvertisedQuality(name: 'Backup 720p')?.label, '720p');
    });

    test('prefers the highest qualityUrls key when present', () {
      final parsed = parseAdvertisedQuality(
        name: 'Channel HD',
        qualityUrls: {'720p': 'https://a', '4K': 'https://b'},
      );
      expect(parsed?.label, '4K');
      expect(parsed?.minHeight, 2160);
    });

    test('returns null for unknown labels', () {
      expect(parseAdvertisedQuality(name: 'Mystery Channel'), isNull);
      expect(parseAdvertisedQuality(name: ''), isNull);
      expect(parseAdvertisedQuality(), isNull);
    });
  });

  group('formatDecodedResolutionLabel', () {
    test('formats common heights', () {
      expect(formatDecodedResolutionLabel(720), '720p');
      expect(formatDecodedResolutionLabel(1080), '1080p');
      expect(formatDecodedResolutionLabel(2160), '4K');
    });

    test('returns null when decoded size is not available yet', () {
      expect(formatDecodedResolutionLabel(null), isNull);
      expect(formatDecodedResolutionLabel(0), isNull);
    });
  });

  group('qualityMismatchNotice', () {
    test('reports a clear advertised vs decoded mismatch', () {
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'Sports 4K'),
          decodedHeight: 720,
        ),
        'Labeled 4K, playing 720p',
      );
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'News 1080p'),
          decodedHeight: 720,
        ),
        'Labeled 1080p, playing 720p',
      );
    });

    test('returns null when labels match or are close enough', () {
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'Local HD'),
          decodedHeight: 720,
        ),
        isNull,
      );
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'Movie 1080p'),
          decodedHeight: 1080,
        ),
        isNull,
      );
    });

    test('returns null for unknown label or missing decoded size', () {
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'Mystery'),
          decodedHeight: 720,
        ),
        isNull,
      );
      expect(
        qualityMismatchNotice(
          advertised: parseAdvertisedQuality(name: 'Sports 4K'),
          decodedHeight: null,
        ),
        isNull,
      );
    });
  });
}
