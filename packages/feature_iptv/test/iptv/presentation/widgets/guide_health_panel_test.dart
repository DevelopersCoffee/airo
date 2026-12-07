import 'package:core_data/core_data.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Guide health (#2163): last good update and source, failure attributed to
/// the source, manual refresh, and a time offset applied to the guide.
void main() {
  late SharedPreferences prefs;
  late MutableXmltvCompactEpgRepository repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    repository = MutableXmltvCompactEpgRepository();
  });

  Future<ProviderContainer> pumpPanel(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        mutableXmltvCompactEpgRepositoryProvider.overrideWithValue(repository),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: GuideHealthPanel()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('shows each source with its host and last good update', (
    tester,
  ) async {
    final store = XmltvSourceStore(PreferencesStore(prefs));
    await store.save(
      XmltvSourceConfig(
        url: 'https://guides.example.com/epg.xml?token=secret',
        lastRefreshedAt: DateTime.utc(2026, 7, 16, 8),
      ),
    );

    await pumpPanel(tester);

    expect(find.text('Your guide · guides.example.com'), findsOneWidget);
    expect(find.textContaining('Updated '), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(find.textContaining('did not respond'), findsNothing);
  });

  testWidgets('a failed refresh is blamed on the source, not playback', (
    tester,
  ) async {
    final store = XmltvSourceStore(PreferencesStore(prefs));
    await store.save(
      XmltvSourceConfig(
        url: 'https://data.example/current/manifest.json',
        kind: XmltvSourceKind.system,
        lastRefreshedAt: DateTime.utc(2026, 7, 16, 8),
        lastError: 'DioException: connection timed out',
      ),
    );

    await pumpPanel(tester);

    expect(find.text('Built-in guide · data.example'), findsOneWidget);
    expect(
      find.textContaining('Showing the last good guide; playback is not'),
      findsOneWidget,
    );
  });

  testWidgets('Refresh guide now runs the manual refresh', (tester) async {
    var refreshes = 0;
    await pumpPanel(
      tester,
      overrides: [
        guideManualRefreshProvider.overrideWithValue(() async => refreshes++),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('guide-refresh-now')));
    await tester.pumpAndSettle();

    expect(refreshes, 1);
  });

  testWidgets('time offset steps by 30 minutes, persists, and reaches the '
      'guide repository', (tester) async {
    final container = await pumpPanel(tester);
    expect(find.text('No offset'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('guide-offset-later')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guide-offset-later')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guide-offset-later')));
    await tester.pumpAndSettle();

    expect(find.text('+1 h 30 min'), findsOneWidget);
    expect(prefs.getInt(guideTimeOffsetMinutesKey), 90);
    expect(repository.timeOffset, const Duration(minutes: 90));
    expect(
      container.read(guideTimeOffsetProvider),
      const Duration(minutes: 90),
    );

    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byKey(const ValueKey('guide-offset-earlier')));
      await tester.pumpAndSettle();
    }
    expect(find.text('-30 min'), findsOneWidget);
    expect(repository.timeOffset, const Duration(minutes: -30));
  });

  test('a stored offset is applied to the repository on startup', () {
    SharedPreferences.setMockInitialValues({guideTimeOffsetMinutesKey: -60});
    return SharedPreferences.getInstance().then((prefs) {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          mutableXmltvCompactEpgRepositoryProvider.overrideWithValue(
            repository,
          ),
        ],
      );
      addTearDown(container.dispose);

      expect(
        container.read(guideTimeOffsetProvider),
        const Duration(hours: -1),
      );
      expect(repository.timeOffset, const Duration(hours: -1));
    });
  });

  test('formatGuideTimeOffset', () {
    expect(formatGuideTimeOffset(Duration.zero), 'No offset');
    expect(formatGuideTimeOffset(const Duration(minutes: 30)), '+30 min');
    expect(formatGuideTimeOffset(const Duration(hours: -2)), '-2 h');
    expect(
      formatGuideTimeOffset(const Duration(hours: 1, minutes: 30)),
      '+1 h 30 min',
    );
  });
}
