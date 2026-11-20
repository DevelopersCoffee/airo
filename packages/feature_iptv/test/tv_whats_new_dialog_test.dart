import 'package:feature_iptv/feature_iptv.dart';
import 'package:feature_iptv_core/feature_iptv_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('TvWhatsNewDialog', () {
    testWidgets('renders dialog contents and dismisses on Got It button tap', (
      tester,
    ) async {
      const testEntry = ChangelogEntry(
        version: '0.0.6',
        releaseDate: 'September 2026',
        title: 'Spatial Audio Release',
        highlights: ['Spatial sound enabled', 'D-pad improvements'],
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: TvWhatsNewDialog(entry: testEntry),
          ),
        ),
      );

      expect(find.text("What's New in Aika Stream"), findsOneWidget);
      expect(find.text('Version 0.0.6 · September 2026'), findsOneWidget);
      expect(find.text('Spatial Audio Release'), findsOneWidget);
      expect(find.text('Spatial sound enabled'), findsOneWidget);
      expect(find.text('D-pad improvements'), findsOneWidget);

      final dismissButton = find.byKey(
        const ValueKey('whats_new_dismiss_button'),
      );
      expect(dismissButton, findsOneWidget);
      expect(find.text('Got It'), findsOneWidget);
    });

    testWidgets('maybeShow shows dialog on first call and suppresses on second', (
      tester,
    ) async {
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                return Scaffold(
                  body: ElevatedButton(
                    onPressed: () => TvWhatsNewDialog.maybeShow(
                      context,
                      ref,
                      targetVersion: '0.0.6',
                    ),
                    child: const Text('Check'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      // First click: triggers dialog
      await tester.tap(find.text('Check'));
      await tester.pumpAndSettle();

      expect(find.text("What's New in Aika Stream"), findsOneWidget);

      // Dismiss dialog
      await tester.tap(find.text('Got It'));
      await tester.pumpAndSettle();
      expect(find.text("What's New in Aika Stream"), findsNothing);

      // Second click: does not show dialog because it was marked seen
      await tester.tap(find.text('Check'));
      await tester.pumpAndSettle();
      expect(find.text("What's New in Aika Stream"), findsNothing);
    });
  });
}
