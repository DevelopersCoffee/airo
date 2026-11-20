import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/presentation/widgets/tv_playlist_qr_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const tvResolutions = [
    Size(960, 540),   // Low-end / 540p UI viewport
    Size(1280, 720),  // 720p HD TV
    Size(1920, 1080), // 1080p FHD TV
  ];

  for (final size in tvResolutions) {
    group('Overscan guardrail at ${size.width.toInt()}x${size.height.toInt()} (#1623)', () {
      testWidgets('TvPlaylistQrDialog dismiss/cancel control stays strictly within overscan bounds', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: TvPlaylistQrDialog(),
              ),
            ),
          ),
        );
        await tester.pump();

        final cancelFinder = find.byKey(const ValueKey('tv-playlist-qr-cancel'));
        expect(cancelFinder, findsOneWidget);

        final cancelRect = tester.getRect(cancelFinder);
        expect(cancelRect.left, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(size.width - cancelRect.right, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(cancelRect.top, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));
        expect(size.height - cancelRect.bottom, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));
      });

      testWidgets('Leanback ad dismiss and resume controls stay strictly within overscan bounds', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var dismissed = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.54),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: 360,
                            maxHeight: 360,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Playback paused'),
                                    TvFocusable(
                                      key: const ValueKey('tv-pause-ad-dismiss-button'),
                                      semanticLabel: 'Resume playback',
                                      autofocus: true,
                                      onSelect: () => dismissed = true,
                                      child: IconButton(
                                        tooltip: 'Resume',
                                        icon: const Icon(Icons.close),
                                        onPressed: () => dismissed = true,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const SizedBox(
                                  height: 200,
                                  child: Placeholder(key: ValueKey('ad-card')),
                                ),
                                const SizedBox(height: 12),
                                TvFocusable(
                                  key: const ValueKey('tv-pause-ad-resume-action'),
                                  semanticLabel: 'Resume playback',
                                  onSelect: () => dismissed = true,
                                  child: ElevatedButton.icon(
                                    icon: const Icon(Icons.play_arrow),
                                    label: const Text('Resume Playback'),
                                    onPressed: () => dismissed = true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pump();

        final dismissFinder = find.byKey(const ValueKey('tv-pause-ad-dismiss-button'));
        expect(dismissFinder, findsOneWidget);
        final dismissRect = tester.getRect(dismissFinder);
        expect(dismissRect.left, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(size.width - dismissRect.right, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(dismissRect.top, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));
        expect(size.height - dismissRect.bottom, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));

        final resumeFinder = find.byKey(const ValueKey('tv-pause-ad-resume-action'));
        expect(resumeFinder, findsOneWidget);
        final resumeRect = tester.getRect(resumeFinder);
        expect(resumeRect.left, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(size.width - resumeRect.right, greaterThanOrEqualTo(TvOverscanConstants.horizontalInset));
        expect(resumeRect.top, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));
        expect(size.height - resumeRect.bottom, greaterThanOrEqualTo(TvOverscanConstants.verticalInset));

        expect(dismissed, isFalse);
        await tester.tap(resumeFinder);
        expect(dismissed, isTrue);
      });
    });
  }
}
