import 'package:airo_app/core/app/tv_shell.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Some TVs still crop the outer edge. The shell keeps a slim 2.5% inset for
/// focusable chrome while backgrounds bleed edge-to-edge (#1429).
void main() {
  group('title-safe geometry', () {
    test('reserves 2.5% of every edge at 1080p (48×27)', () {
      final insets = tvTitleSafeInsets(const Size(1920, 1080));

      expect(insets.left, 48);
      expect(insets.right, 48);
      expect(insets.top, 27);
      expect(insets.bottom, 27);
    });

    test('is 24×13.5 on the Fire TV logical canvas', () {
      final insets = tvTitleSafeInsets(const Size(960, 540));

      expect(insets.left, 24);
      expect(insets.right, 24);
      expect(insets.top, 13.5);
      expect(insets.bottom, 13.5);
    });

    test('scales with the viewport rather than assuming 1080p', () {
      final insets = tvTitleSafeInsets(const Size(3840, 2160));

      expect(insets.left, 96);
      expect(insets.top, 54);
    });

    test('keeps focusable chrome inside the croppable band', () {
      // Pre-fix measurement: sidebar content sat at x=32 of the raw panel.
      // The slim inset must still clear that overhang.
      final insets = tvTitleSafeInsets(const Size(1920, 1080));
      const measuredLeftmostContentBeforeFix = 32.0;

      expect(
        insets.left,
        greaterThanOrEqualTo(measuredLeftmostContentBeforeFix),
        reason: 'the inset has to be at least as wide as the observed overhang',
      );
    });
  });

  group('shell applies the inset', () {
    Future<void> pumpShell(
      WidgetTester tester, {
      required bool fullscreen,
    }) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            isFullscreenModeProvider.overrideWith((ref) => fullscreen),
          ],
          child: const MaterialApp(home: TvShell(child: SizedBox.shrink())),
        ),
      );
      await tester.pump();
    }

    testWidgets('Home keeps its top inset and bleeds right and bottom', (
      tester,
    ) async {
      await pumpShell(tester, fullscreen: false);

      final padding = tester.widget<Padding>(
        find.byKey(const Key('tv-title-safe-inset')),
      );

      expect(
        padding.padding,
        const EdgeInsets.only(top: 27),
        reason:
            'Home rails run off the right and bottom edges; its text and '
            'focused cards keep their own padding',
      );
    });

    testWidgets('fullscreen playback is not inset', (tester) async {
      await pumpShell(tester, fullscreen: true);

      final padding = tester.widget<Padding>(
        find.byKey(const Key('tv-title-safe-inset')),
      );
      expect(
        padding.padding,
        EdgeInsets.zero,
        reason:
            'video should fill the panel; losing picture to overscan is normal, '
            'losing navigation is not',
      );
    });
  });
}
