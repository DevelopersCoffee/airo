import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('defaultAiroTvChangelog', () {
    test('contains ordered release entries down to v0.0.1', () {
      expect(defaultAiroTvChangelog, isNotEmpty);
      expect(defaultAiroTvChangelog.first.version, '0.0.6');
      expect(defaultAiroTvChangelog.last.version, '0.0.1');
      expect(latestAiroTvChangelogEntry?.version, '0.0.6');
    });

    test('each entry has non-empty title, releaseDate, and highlights', () {
      for (final entry in defaultAiroTvChangelog) {
        expect(entry.version, isNotEmpty);
        expect(entry.title, isNotEmpty);
        expect(entry.releaseDate, isNotEmpty);
        expect(entry.highlights, isNotEmpty);
        for (final highlight in entry.highlights) {
          expect(highlight.trim(), isNotEmpty);
        }
      }
    });

    test('value equality by version', () {
      const entry1 = ChangelogEntry(
        version: '1.0.0',
        releaseDate: '2026',
        title: 'Title',
        highlights: ['H1'],
      );
      const entry2 = ChangelogEntry(
        version: '1.0.0',
        releaseDate: 'Different Date',
        title: 'Different Title',
        highlights: [],
      );
      expect(entry1, equals(entry2));
      expect(entry1.hashCode, equals(entry2.hashCode));
    });
  });
}
