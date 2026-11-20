import 'package:core_ui/core_ui.dart';
import 'dart:io';

import 'package:core_data/core_data.dart';
import 'package:dio/dio.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    resetPlaylistSourceSheetOpenForTesting();
  });

  Future<ProviderContainer> buildContainer({
    Map<String, Object> preferences = const {},
  }) async {
    SharedPreferences.setMockInitialValues(preferences);
    final prefs = await SharedPreferences.getInstance();
    return ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        secureStoreProvider.overrideWithValue(InMemorySecureStore()),
        m3uSourceParserFactoryProvider.overrideWithValue(
          (sourceId) => M3UParserService(
            dio: Dio(),
            prefs: prefs,
            sourceId: sourceId,
            cacheDirectoryProvider: () async => Directory.systemTemp,
            downloadDirectoryProvider: () async => Directory.systemTemp,
          ),
        ),
      ],
    );
  }

  Future<void> pumpManager(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.binding.setSurfaceSize(const Size(412, 915));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: PlaylistSourceManagerSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpTvManagerDialog(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
      resetPlaylistSourceSheetOpenForTesting();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) {
              return Scaffold(
                body: Center(
                  child: TvFocusable(
                    autofocus: true,
                    onSelect: () {
                      showPlaylistSourceSheet(context, ref);
                    },
                    child: const SizedBox(
                      width: 240,
                      height: 64,
                      child: Center(child: Text('Open playlist sources')),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
  }

  testWidgets('shows the existing Pixel playlist as a named source', (
    tester,
  ) async {
    final container = await buildContainer(
      preferences: const {
        'iptv_user_playlist_url': 'https://iptv-org.github.io/iptv/index.m3u',
      },
    );
    addTearDown(container.dispose);

    await pumpManager(tester, container);

    expect(find.text('Playlist sources'), findsOneWidget);
    expect(find.text('1 playlist source'), findsOneWidget);
    expect(find.text('IPTV.org'), findsOneWidget);
    expect(find.text('iptv-org.github.io/iptv/index.m3u'), findsOneWidget);
  });

  testWidgets('adds a second playlist from a typed URL', (tester) async {
    final container = await buildContainer(
      preferences: const {
        'iptv_user_playlist_url': 'https://iptv-org.github.io/iptv/index.m3u',
      },
    );
    addTearDown(container.dispose);
    await pumpManager(tester, container);

    await tester.tap(find.byKey(const ValueKey('playlist-source-add-button')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('playlist-source-label-field')),
      'Country list',
    );
    await tester.enterText(
      find.byKey(const ValueKey('playlist-source-url-field')),
      'https://example.com/country.m3u',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-source-save-button')));
    await tester.pumpAndSettle();

    expect(find.text('2 playlist sources'), findsOneWidget);
    expect(find.text('IPTV.org'), findsOneWidget);
    expect(find.text('Country list'), findsOneWidget);
    final sources = await container.read(
      configuredContentSourcesProvider.future,
    );
    expect(sources, hasLength(2));
  });

  testWidgets('validates malformed URLs before persistence', (tester) async {
    final container = await buildContainer();
    addTearDown(container.dispose);
    await pumpManager(tester, container);

    await tester.tap(find.byKey(const ValueKey('playlist-source-add-button')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('playlist-source-label-field')),
      'Broken',
    );
    await tester.enterText(
      find.byKey(const ValueKey('playlist-source-url-field')),
      'not-a-url',
    );
    await tester.tap(find.byKey(const ValueKey('playlist-source-save-button')));
    await tester.pump();

    expect(
      find.text('Enter a valid http:// or https:// playlist URL.'),
      findsOneWidget,
    );
    expect(
      await container.read(configuredContentSourcesProvider.future),
      isEmpty,
    );
  });

  testWidgets('removes one playlist while keeping its sibling', (tester) async {
    final container = await buildContainer();
    addTearDown(container.dispose);
    await container.read(
      addM3uContentSourceProvider((
        label: 'News',
        url: 'https://example.com/news.m3u',
      )).future,
    );
    await container.read(
      addM3uContentSourceProvider((
        label: 'Sports',
        url: 'https://example.com/sports.m3u',
      )).future,
    );
    await pumpManager(tester, container);

    await tester.tap(find.byTooltip('Remove News'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Other playlist sources and their channels will stay available.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pump();

    expect(find.widgetWithText(ListTile, 'News'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Sports'), findsOneWidget);
    await tester.pumpAndSettle();
    final sources = await container.read(
      configuredContentSourcesProvider.future,
    );
    expect(sources.map((source) => source.label), ['Sports']);
  });

  testWidgets('primary touch actions meet the 48 dp target', (tester) async {
    final container = await buildContainer(
      preferences: const {
        'iptv_user_playlist_url': 'https://iptv-org.github.io/iptv/index.m3u',
      },
    );
    addTearDown(container.dispose);
    await pumpManager(tester, container);

    expect(
      tester
          .getSize(find.byKey(const ValueKey('playlist-source-add-button')))
          .height,
      greaterThanOrEqualTo(48),
    );
    final removeTarget = tester.getSize(find.byTooltip('Remove IPTV.org'));
    expect(removeTarget.width, greaterThanOrEqualTo(48));
    expect(removeTarget.height, greaterThanOrEqualTo(48));
  });

  testWidgets('TV dialog owns focus and CENTER opens the add-playlist form', (
    tester,
  ) async {
    final container = await buildContainer();
    addTearDown(container.dispose);
    await pumpTvManagerDialog(tester, container);

    final addButton = find.byKey(const ValueKey('playlist-source-add-button'));
    final addFocusable = tester.widget<TvFocusable>(
      find.ancestor(of: addButton, matching: find.byType(TvFocusable)),
    );
    expect(addFocusable.focusNode?.hasPrimaryFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Add playlist'), findsOneWidget);
    expect(find.byType(ActionChip), findsNothing);
    final labelField = tester.widget<TextField>(
      find.byKey(const ValueKey('playlist-source-label-field')),
    );
    expect(labelField.focusNode?.hasPrimaryFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets('TV playlist panel keeps Save and Cancel above the IME', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = await buildContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                size: const Size(1280, 720),
                viewInsets: const EdgeInsets.only(bottom: 280),
              ),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const PlaylistSourceManagerSheet(
            initialUrl: 'https://example.com/news.m3u',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Add playlist'), findsOneWidget);
    final saveRect = tester.getRect(
      find.byKey(const ValueKey('playlist-source-save-button')),
    );
    final cancelRect = tester.getRect(find.text('Cancel'));
    const keyboardTop = 720.0 - 280.0;
    expect(saveRect.bottom, lessThanOrEqualTo(keyboardTop));
    expect(cancelRect.bottom, lessThanOrEqualTo(keyboardTop));
  });

  testWidgets('TV playlist source rows stay D-pad reachable', (tester) async {
    final container = await buildContainer();
    addTearDown(container.dispose);
    await container.read(
      addM3uContentSourceProvider((
        label: 'News',
        url: 'https://example.com/news.m3u',
      )).future,
    );
    await container.read(
      addM3uContentSourceProvider((
        label: 'Sports',
        url: 'https://example.com/sports.m3u',
      )).future,
    );
    await pumpTvManagerDialog(tester, container);

    expect(find.text('News'), findsOneWidget);
    expect(find.text('Sports'), findsOneWidget);

    final newsRow = find.ancestor(
      of: find.byKey(const ValueKey('playlist-source-row-News')),
      matching: find.byType(TvFocusable),
    );
    final sportsRow = find.ancestor(
      of: find.byKey(const ValueKey('playlist-source-row-Sports')),
      matching: find.byType(TvFocusable),
    );
    final newsFocus = tester.widget<TvFocusable>(newsRow);
    newsFocus.focusNode!.requestFocus();
    await tester.pump();
    expect(newsFocus.focusNode!.hasPrimaryFocus, isTrue);

    final sportsFocus = tester.widget<TvFocusable>(sportsRow);
    sportsFocus.focusNode!.requestFocus();
    await tester.pump();
    expect(sportsFocus.focusNode!.hasPrimaryFocus, isTrue);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Fire TV BACK leaves the playlist form after dismissing its keyboard',
    (tester) async {
      final container = await buildContainer();
      addTearDown(container.dispose);
      await pumpTvManagerDialog(tester, container);

      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      final labelField = tester.widget<TextField>(
        find.byKey(const ValueKey('playlist-source-label-field')),
      );
      labelField.focusNode!.requestFocus();
      await tester.pump();
      expect(labelField.focusNode!.hasPrimaryFocus, isTrue);

      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      await tester.pump();

      expect(find.text('Playlist sources'), findsOneWidget);
      expect(labelField.focusNode!.hasFocus, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Playlist sources'), findsNothing);
      expect(find.text('Open playlist sources'), findsOneWidget);
    },
  );

  testWidgets(
    'Fire TV: D-pad DOWN in add-playlist form smoothly reaches Add source without leaving sheet',
    (tester) async {
      final container = await buildContainer();
      addTearDown(container.dispose);
      await pumpTvManagerDialog(tester, container);

      // Open add form by activating 'Add playlist source'
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();

      expect(find.text('Add playlist'), findsOneWidget);
      final labelFinder = find.byKey(
        const ValueKey('playlist-source-label-field'),
      );
      final urlFinder = find.byKey(const ValueKey('playlist-source-url-field'));
      final saveFinder = find.byKey(
        const ValueKey('playlist-source-save-button'),
      );
      final cancelFinder = find.text('Cancel');

      final labelNode = tester.widget<TextField>(labelFinder).focusNode!;
      final urlNode = tester.widget<TextField>(urlFinder).focusNode!;
      final saveFocusable = tester.widget<TvFocusable>(
        find.ancestor(of: saveFinder, matching: find.byType(TvFocusable)),
      );
      final saveNode = saveFocusable.focusNode!;
      final cancelFocusable = tester.widget<TvFocusable>(
        find.ancestor(of: cancelFinder, matching: find.byType(TvFocusable)),
      );
      final cancelNode = cancelFocusable.focusNode!;

      expect(labelNode.hasFocus, isTrue);

      // Navigate down from label field -> url field
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(urlNode.hasFocus, isTrue);

      // Navigate down from url field -> Add source button directly
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(saveNode.hasFocus, isTrue);

      // Pressing DOWN on Add source stays trapped on Add source
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(saveNode.hasFocus, isTrue);

      // Navigate left from Add source -> Cancel
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(cancelNode.hasFocus, isTrue);

      // Navigate right from Cancel -> Add source
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(saveNode.hasFocus, isTrue);

      // Navigate up from Add source -> url field
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(urlNode.hasFocus, isTrue);

      // Navigate up from url field -> label field
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(labelNode.hasFocus, isTrue);

      // Navigate up from label field -> close button
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Close playlist sources'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('Fire TV BACK key (goBack) dismisses playlist sources sheet', (
    tester,
  ) async {
    final container = await buildContainer();
    addTearDown(container.dispose);
    await pumpTvManagerDialog(tester, container);

    expect(find.text('Playlist sources'), findsOneWidget);

    // Send Fire TV remote BACK key (physical escape / logical goBack)
    await tester.sendKeyEvent(
      LogicalKeyboardKey.goBack,
      physicalKey: PhysicalKeyboardKey.escape,
    );
    await tester.pumpAndSettle();

    expect(find.text('Playlist sources'), findsNothing);
    expect(find.text('Open playlist sources'), findsOneWidget);
  });

  testWidgets(
    'showPlaylistSourceSheet does not stack duplicate instances when called while open',
    (tester) async {
      final container = await buildContainer();
      addTearDown(container.dispose);

      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      late BuildContext rootContext;
      late WidgetRef rootRef;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                rootContext = context;
                rootRef = ref;
                return const Scaffold(body: Text('Root Screen'));
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // First open
      showPlaylistSourceSheet(rootContext, rootRef);
      await tester.pumpAndSettle();

      expect(find.text('Playlist sources'), findsOneWidget);

      // Attempt to open a second copy while first is still showing
      showPlaylistSourceSheet(rootContext, rootRef);
      await tester.pumpAndSettle();

      // Still only one instance
      expect(find.text('Playlist sources'), findsOneWidget);

      // Dismiss the single instance
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();

      expect(find.text('Playlist sources'), findsNothing);

      // Re-opening after dismiss succeeds cleanly
      showPlaylistSourceSheet(rootContext, rootRef);
      await tester.pumpAndSettle();

      expect(find.text('Playlist sources'), findsOneWidget);

      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(find.text('Playlist sources'), findsNothing);
    },
  );
}
