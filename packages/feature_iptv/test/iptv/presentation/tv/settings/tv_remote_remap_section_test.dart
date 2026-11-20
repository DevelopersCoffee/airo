import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:leak_tracker_flutter_testing/leak_tracker_flutter_testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LeakTesting.settings = LeakTesting.settings.withIgnored(
      allNotDisposed: true,
    );
  });

  Future<void> pumpSection(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: const MaterialApp(
          home: Scaffold(
            body: TvRemoteRemapSection(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'TvRemoteRemapSection renders title, triggers and protected system keys (#1620)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await pumpSection(
        tester,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // Title & descriptions
      expect(find.text('Remote & Keyboard Remapping'), findsOneWidget);
      expect(find.text('Reset to Defaults'), findsOneWidget);
      expect(find.text('CONFIGURABLE BUTTONS & SHORTCUTS'), findsOneWidget);

      // Verify top remappable triggers exist
      expect(find.byKey(const ValueKey('tv-remap-trigger-red:short')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-remap-trigger-green:short')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-remap-trigger-yellow:short')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-remap-trigger-blue:short')), findsOneWidget);

      // Scroll to view select:long and system-reserved keys section
      await tester.scrollUntilVisible(
        find.text('Home Button'),
        150,
      );

      expect(find.byKey(const ValueKey('tv-remap-trigger-select:long')), findsOneWidget);
      expect(find.text('SYSTEM-RESERVED KEYS (PROTECTED)'), findsOneWidget);
      expect(find.text('Back Button'), findsOneWidget);
      expect(find.text('Home Button'), findsOneWidget);
      expect(find.text('Reserved'), findsWidgets);
    },
  );

  testWidgets(
    'selecting a trigger opens action dialog and remaps action (#1620)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await pumpSection(
        tester,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // Tap on Red Button trigger
      final redTrigger = find.byKey(const ValueKey('tv-remap-trigger-red:short'));
      expect(redTrigger, findsOneWidget);
      expect(find.text('Toggle Favorite'), findsOneWidget);

      await tester.tap(redTrigger);
      await tester.pumpAndSettle();

      // Dialog opens
      expect(find.text('Assign Action to Red Button'), findsOneWidget);
      final option = find.byKey(const ValueKey('tv-remap-option-channelDown'));
      expect(option, findsOneWidget);

      // Select channelDown option (at top of dialog list)
      await tester.tap(option);
      await tester.pumpAndSettle();

      // Dialog closes and Red Button now shows Previous Channel
      expect(find.text('Assign Action to Red Button'), findsNothing);
      expect(find.text('Previous Channel'), findsWidgets);
    },
  );

  testWidgets(
    'Reset to Defaults button restores original action mappings (#1620)',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await pumpSection(
        tester,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
        ],
      );

      // First remap Red Button to channelDown
      await tester.tap(find.byKey(const ValueKey('tv-remap-trigger-red:short')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tv-remap-option-channelDown')));
      await tester.pumpAndSettle();

      expect(find.text('Previous Channel'), findsWidgets);

      // Tap Reset to Defaults
      await tester.tap(find.byKey(const ValueKey('tv-remap-reset-defaults-button')));
      await tester.pumpAndSettle();

      // Red Button should be back to Toggle Favorite
      expect(find.text('Toggle Favorite'), findsOneWidget);
    },
  );
}
