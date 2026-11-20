import 'package:feature_iptv/feature_iptv.dart';
import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TvChangelogSection', () {
    testWidgets('renders all entries and highlight bullet points', (
      tester,
    ) async {
      const testEntries = [
        ChangelogEntry(
          version: '1.2.0',
          releaseDate: 'October 2026',
          title: 'Update 1.2.0',
          highlights: ['First highlight item', 'Second highlight item'],
        ),
        ChangelogEntry(
          version: '1.1.0',
          releaseDate: 'September 2026',
          title: 'Update 1.1.0',
          highlights: ['Older highlight item'],
        ),
      ];

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TvChangelogSection(entries: testEntries),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('tv_changelog_list')), findsOneWidget);
      expect(find.text('v1.2.0'), findsOneWidget);
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('Update 1.2.0'), findsOneWidget);
      expect(find.text('First highlight item'), findsOneWidget);
      expect(find.text('Second highlight item'), findsOneWidget);

      expect(find.text('v1.1.0'), findsOneWidget);
      expect(find.text('September 2026'), findsOneWidget);
      expect(find.text('Update 1.1.0'), findsOneWidget);
      expect(find.text('Older highlight item'), findsOneWidget);
    });

    testWidgets('renders empty message when no entries provided', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TvChangelogSection(entries: []),
          ),
        ),
      );

      expect(find.text('No changelog entries available.'), findsOneWidget);
    });
  });
}
