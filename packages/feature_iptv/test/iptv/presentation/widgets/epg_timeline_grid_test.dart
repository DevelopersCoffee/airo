import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:feature_iptv/application/providers/guide_providers.dart';
import 'package:feature_iptv/application/providers/iptv_providers.dart';
import 'package:feature_iptv/presentation/widgets/epg_timeline_grid.dart';
import 'package:platform_channels/platform_channels.dart';
import 'package:platform_epg/platform_epg.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  const channel = IPTVChannel(
    id: 'channel-1',
    name: 'Example Channel',
    streamUrl: 'https://example.com/stream.m3u8',
    group: 'News',
  );

  Future<ProviderContainer> buildContainer(
    CompactEpgWindow window, {
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iptvChannelsProvider.overrideWith((ref) async => [channel]),
        guidePagedWindowProvider.overrideWith(
          () => _FakePagedNotifier(_pagedStateFor(window)),
        ),
        guideWindowStartProvider.overrideWithValue(window.windowStart),
        guideWindowDurationProvider.overrideWith(
          (ref) => window.windowEnd.difference(window.windowStart),
        ),
        if (now != null)
          nowTickerProvider.overrideWith((ref) => Stream.value(now)),
      ],
    );
  }

  testWidgets(
    'renders a row per channel with a program block for each programme',
    (tester) async {
      final now = DateTime.utc(2026, 7, 17, 12);
      final window = CompactEpgWindow(
        entries: [
          CompactEpgWindowEntry(
            channelId: 'channel-1',
            channelName: 'Example Channel',
            programs: [
              CompactEpgProgram(
                programId: 'p1',
                title: 'Morning Show',
                startsAt: now,
                endsAt: now.add(const Duration(hours: 1)),
              ),
            ],
          ),
        ],
        windowStart: now,
        windowEnd: now.add(const Duration(hours: 3)),
        generatedAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        source: CompactEpgSliceSource.localCache,
      );
      final container = await buildContainer(window);
      addTearDown(container.dispose);

      IPTVChannel? selected;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1280, 720),
                navigationMode: NavigationMode.directional,
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 1280,
                  height: 720,
                  child: EpgTimelineGrid(onChannelSelect: (c) => selected = c),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Example Channel'), findsOneWidget);
      expect(find.text('Morning Show'), findsOneWidget);
      // Nothing was tapped/selected in this test — confirms onChannelSelect
      // isn't called spuriously on render.
      expect(selected, isNull);
    },
  );

  testWidgets('renders merged schedule gaps as non-programme listings', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 7, 17, 12);
    final window = CompactEpgWindow(
      entries: [
        CompactEpgWindowEntry(
          channelId: 'channel-1',
          channelName: 'Example Channel',
          programs: const [],
          gaps: [
            CompactEpgGap(
              startsAt: now,
              endsAt: now.add(const Duration(hours: 1)),
            ),
          ],
        ),
      ],
      windowStart: now,
      windowEnd: now.add(const Duration(hours: 3)),
      generatedAt: now,
      expiresAt: now.add(const Duration(hours: 1)),
      source: CompactEpgSliceSource.localCache,
    );
    final container = await buildContainer(window);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 720),
              navigationMode: NavigationMode.directional,
            ),
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('No listing'), findsOneWidget);
    expect(find.bySemanticsLabel('No programme information'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('shows empty state when there are no channels', (tester) async {
    final now = DateTime.utc(2026, 7, 17, 12);
    final window = CompactEpgWindow(
      entries: const [],
      windowStart: now,
      windowEnd: now.add(const Duration(hours: 3)),
      generatedAt: now,
      expiresAt: now.add(const Duration(hours: 1)),
      source: CompactEpgSliceSource.unavailable,
    );
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iptvChannelsProvider.overrideWith((ref) async => const []),
        guidePagedWindowProvider.overrideWith(
          () => _FakePagedNotifier(_pagedStateFor(window)),
        ),
        guideWindowStartProvider.overrideWithValue(window.windowStart),
        guideWindowDurationProvider.overrideWith(
          (ref) => window.windowEnd.difference(window.windowStart),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 720),
              navigationMode: NavigationMode.directional,
            ),
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('No channels to show yet.'), findsOneWidget);
  });

  testWidgets(
    'virtualizes channel rows: 500 channels render far fewer row widgets',
    (tester) async {
      final now = DateTime.utc(2026, 7, 17, 12);
      final manyChannels = [
        for (var i = 0; i < 500; i++)
          IPTVChannel(
            id: 'channel-$i',
            name: 'Channel $i',
            streamUrl: 'https://example.com/stream-$i.m3u8',
            group: 'News',
          ),
      ];
      final window = CompactEpgWindow(
        entries: [
          for (var i = 0; i < 500; i++)
            CompactEpgWindowEntry(
              channelId: 'channel-$i',
              channelName: 'Channel $i',
              programs: [
                CompactEpgProgram(
                  programId: 'p-$i',
                  title: 'Show $i',
                  startsAt: now,
                  endsAt: now.add(const Duration(hours: 1)),
                ),
              ],
            ),
        ],
        windowStart: now,
        windowEnd: now.add(const Duration(hours: 3)),
        generatedAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        source: CompactEpgSliceSource.localCache,
      );
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          iptvChannelsProvider.overrideWith((ref) async => manyChannels),
          guidePagedWindowProvider.overrideWith(
            () => _FakePagedNotifier(_pagedStateFor(window)),
          ),
          guideWindowStartProvider.overrideWithValue(window.windowStart),
          guideWindowDurationProvider.overrideWith(
            (ref) => window.windowEnd.difference(window.windowStart),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1280, 720),
                navigationMode: NavigationMode.directional,
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 1280,
                  height: 720,
                  child: EpgTimelineGrid(onChannelSelect: (_) {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // ValueKey<String>.toString() quotes string values (e.g.
      // "[<'epg_row_channel-0'>]"), so the prefix check must include the
      // leading quote.
      final builtRowCount = find
          .byWidgetPredicate(
            (widget) => widget.key.toString().startsWith("[<'epg_row_"),
          )
          .evaluate()
          .length;

      expect(builtRowCount, greaterThan(0));
      expect(builtRowCount, lessThan(30));
    },
  );

  testWidgets(
    'moving D-pad focus onto a program block does not crash the shared '
    'timeline ScrollController (regression: ScrollController.position '
    'requires exactly one attached position, but header + every visible '
    'row attach simultaneously)',
    (tester) async {
      final now = DateTime.utc(2026, 7, 17, 12);
      const channelTwo = IPTVChannel(
        id: 'channel-2',
        name: 'Second Channel',
        streamUrl: 'https://example.com/stream-2.m3u8',
        group: 'News',
      );
      final window = CompactEpgWindow(
        entries: [
          CompactEpgWindowEntry(
            channelId: 'channel-1',
            channelName: 'Example Channel',
            programs: [
              CompactEpgProgram(
                programId: 'p1',
                title: 'Morning Show',
                startsAt: now,
                endsAt: now.add(const Duration(hours: 1)),
              ),
            ],
          ),
          CompactEpgWindowEntry(
            channelId: 'channel-2',
            channelName: 'Second Channel',
            programs: [
              CompactEpgProgram(
                programId: 'p2',
                title: 'Second Show',
                startsAt: now,
                endsAt: now.add(const Duration(hours: 1)),
              ),
            ],
          ),
        ],
        windowStart: now,
        windowEnd: now.add(const Duration(hours: 3)),
        generatedAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        source: CompactEpgSliceSource.localCache,
      );
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          iptvChannelsProvider.overrideWith(
            (ref) async => [channel, channelTwo],
          ),
          guidePagedWindowProvider.overrideWith(
            () => _FakePagedNotifier(_pagedStateFor(window)),
          ),
          guideWindowStartProvider.overrideWithValue(window.windowStart),
          guideWindowDurationProvider.overrideWith(
            (ref) => window.windowEnd.difference(window.windowStart),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(1280, 720),
                navigationMode: NavigationMode.directional,
              ),
              child: Scaffold(
                body: SizedBox(
                  width: 1280,
                  height: 720,
                  child: EpgTimelineGrid(onChannelSelect: (_) {}),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Sanity check: both rows (and the header) are built and sharing the
      // single timeline ScrollController simultaneously — the precondition
      // for the crash this test guards against.
      expect(find.text('Example Channel'), findsOneWidget);
      expect(find.text('Second Channel'), findsOneWidget);

      // No widget has focus yet. Sending a D-pad direction moves Flutter's
      // directional focus traversal onto the nearest focusable. Since the
      // channel label (left column) and the row's _ProgramBlock (right
      // column) are BOTH focusable now (the label was made focusable so a
      // channel with no programmes still has a tap/select target), Flutter's
      // findFirstFocusInDirection fallback — which sorts by ascending
      // rect.left for a rightward move — always lands the very first
      // arrowRight on the label, not the program block. A second arrowRight
      // is required to move focus rightward off the label and onto the
      // first program block in that same row.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      // Explicitly verify focus landed on the "Morning Show" program block
      // (not the "Example Channel" label) before proceeding — this is what
      // makes the test actually exercise _ProgramBlock.onFocus ->
      // EpgTimelineGrid._scrollTimelineTo, the crash path this test guards.
      // Resolve the block's own TvFocusable node rather than calling Focus.of
      // from the Text's context: TvFocusable wraps its child in ExcludeFocus,
      // so the nearest ancestor Focus of the Text is now that exclusion node,
      // which never reports focus. The outermost Focus inside the TvFocusable
      // is the one that actually holds it.
      final programBlock = find.ancestor(
        of: find.text('Morning Show'),
        matching: find.byType(TvFocusable),
      );
      final programBlockFocus = tester.widget<Focus>(
        find.descendant(of: programBlock, matching: find.byType(Focus)).first,
      );
      expect(
        programBlockFocus.focusNode?.hasFocus ?? false,
        isTrue,
        reason:
            'expected the second arrowRight to move focus off the channel '
            'label and onto the "Morning Show" program block',
      );

      // Moving down from the focused program block re-triggers onFocus for
      // the corresponding block in the row below, which is exactly what
      // threw StateError('Bad state: Too many elements') before the fix
      // (ScrollController.position requires exactly one attached
      // ScrollPosition, but header + 2 rows are attached at once).
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();

      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('airing blocks show a progress fill and minutes-left label', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 7, 17, 12, 15);
    final window = CompactEpgWindow(
      entries: [
        CompactEpgWindowEntry(
          channelId: 'channel-1',
          channelName: 'Example Channel',
          programs: [
            CompactEpgProgram(
              programId: 'p-airing',
              title: 'Airing Now',
              startsAt: now.subtract(const Duration(minutes: 15)),
              endsAt: now.add(const Duration(minutes: 45)),
            ),
          ],
        ),
      ],
      windowStart: now.subtract(const Duration(minutes: 30)),
      windowEnd: now.add(const Duration(hours: 2, minutes: 30)),
      generatedAt: now,
      expiresAt: now.add(const Duration(hours: 1)),
      source: CompactEpgSliceSource.localCache,
    );
    final container = await buildContainer(window, now: now);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 720),
              navigationMode: NavigationMode.directional,
            ),
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Airing Now'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('45 min left'), findsOneWidget);
  });

  testWidgets('Jump to Present control re-scrolls the timeline to now', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 7, 17, 12);
    final windowStart = now.subtract(const Duration(minutes: 30));
    final window = CompactEpgWindow(
      entries: [
        CompactEpgWindowEntry(
          channelId: 'channel-1',
          channelName: 'Example Channel',
          programs: [
            CompactEpgProgram(
              programId: 'p-now',
              title: 'Now Show',
              startsAt: now,
              endsAt: now.add(const Duration(hours: 1)),
            ),
            CompactEpgProgram(
              programId: 'p-late',
              title: 'Late Show',
              startsAt: now.add(const Duration(hours: 5)),
              endsAt: now.add(const Duration(hours: 6)),
            ),
          ],
        ),
      ],
      windowStart: windowStart,
      windowEnd: windowStart.add(const Duration(hours: 8)),
      generatedAt: now,
      expiresAt: now.add(const Duration(hours: 1)),
      source: CompactEpgSliceSource.localCache,
    );
    final container = await buildContainer(window, now: now);
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 720),
              navigationMode: NavigationMode.directional,
            ),
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('epg_jump_to_present')), findsOneWidget);
    double textLeft(String text) => tester.getTopLeft(find.text(text)).dx;

    expect(textLeft('Now Show'), greaterThan(220));
    expect(textLeft('Now Show'), lessThan(1280));
    expect(textLeft('Late Show'), greaterThan(1280));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();

    expect(textLeft('Late Show'), greaterThan(220));
    expect(textLeft('Late Show'), lessThan(1280));
    expect(textLeft('Now Show'), lessThan(220));

    await tester.tap(find.byKey(const ValueKey('epg_jump_to_present')));
    await tester.pumpAndSettle();

    expect(textLeft('Now Show'), greaterThan(220));
    expect(textLeft('Now Show'), lessThan(1280));
  });

  testWidgets('time ruler shows the window start in local time, not UTC', (
    tester,
  ) async {
    final windowStart = DateTime.utc(2026, 7, 17, 11);
    final window = CompactEpgWindow(
      entries: const [],
      windowStart: windowStart,
      windowEnd: windowStart.add(const Duration(hours: 3)),
      generatedAt: windowStart,
      expiresAt: windowStart.add(const Duration(hours: 1)),
      source: CompactEpgSliceSource.localCache,
    );
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        iptvChannelsProvider.overrideWith((ref) async => [channel]),
        guidePagedWindowProvider.overrideWith(
          () => _FakePagedNotifier(_pagedStateFor(window)),
        ),
        guideWindowStartProvider.overrideWithValue(windowStart),
        guideWindowDurationProvider.overrideWith(
          (ref) => window.windowEnd.difference(window.windowStart),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: Size(1280, 720),
              navigationMode: NavigationMode.directional,
            ),
            child: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final context = tester.element(find.byType(EpgTimelineGrid));
    final localLabel = TimeOfDay.fromDateTime(
      windowStart.toLocal(),
    ).format(context);
    expect(find.text(localLabel), findsOneWidget);

    // Guard against regressing to raw-UTC labels on machines where local
    // time differs from UTC (no-op on UTC CI runners).
    final utcLabel = TimeOfDay.fromDateTime(windowStart).format(context);
    if (utcLabel != localLabel) {
      expect(find.text(utcLabel), findsNothing);
    }
  });

  testWidgets(
    'catch-up gap check: past programme shows honest message when not supported',
    (tester) async {
      final now = DateTime.utc(2026, 7, 17, 12);
      final pastStart = now.subtract(const Duration(hours: 2));
      final pastEnd = now.subtract(const Duration(hours: 1));

      final window = CompactEpgWindow(
        entries: [
          CompactEpgWindowEntry(
            channelId: 'channel-1',
            channelName: 'Example Channel',
            programs: [
              CompactEpgProgram(
                programId: 'past-p1',
                title: 'Yesterday News',
                startsAt: pastStart,
                endsAt: pastEnd,
              ),
            ],
          ),
        ],
        windowStart: pastStart,
        windowEnd: now.add(const Duration(hours: 2)),
        generatedAt: now,
        expiresAt: now.add(const Duration(hours: 1)),
        source: CompactEpgSliceSource.localCache,
      );

      final container = await buildContainer(window, now: now);
      addTearDown(container.dispose);

      var programSelected = false;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1280,
                height: 720,
                child: EpgTimelineGrid(
                  onProgramSelect: (ch, p) {
                    programSelected = true;
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Tap on the past program
      await tester.tap(find.text('Yesterday News'));
      await tester.pump();

      // SnackBar with honest error must appear, and onProgramSelect must NOT be called
      expect(
        find.text(
          'Catch-up is not supported for Example Channel by this provider.',
        ),
        findsOneWidget,
      );
      expect(programSelected, isFalse);
    },
  );
}

GuidePagedWindowState _pagedStateFor(CompactEpgWindow window) {
  return GuidePagedWindowState(
    earliestStart: window.windowStart,
    loadedThrough: window.windowEnd,
    window: window,
  );
}

class _FakePagedNotifier extends GuidePagedWindowNotifier {
  _FakePagedNotifier(this._state);

  final GuidePagedWindowState _state;

  @override
  GuidePagedWindowState build() => _state;
}
