import 'package:core_data/core_data.dart';
import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/application/providers/content_source_providers.dart';
import 'package:feature_iptv/application/providers/iptv_providers.dart';
import 'package:feature_iptv/application/providers/parental_pin_providers.dart';
import 'package:feature_iptv/presentation/tv/settings/tv_parental_pin_section.dart';
import 'package:feature_iptv/presentation/widgets/tv_pin_entry_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SecureStore secureStore;
  late SharedPreferences prefs;

  setUp(() async {
    secureStore = InMemorySecureStore();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Widget buildTestWidget({Widget? child}) {
    return ProviderScope(
      overrides: [
        secureStoreProvider.overrideWithValue(secureStore),
        sharedPreferencesProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: child ?? const TvParentalPinSection(),
        ),
      ),
    );
  }

  group('TvParentalPinSection widget tests (#1625)', () {
    testWidgets('renders initial unconfigured state and opens PIN creation', (tester) async {
      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Parental PIN Not Set'), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-parental-set-pin-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-parental-settings-lock-tile')), findsOneWidget);

      // Tap Set PIN button
      await tester.tap(find.byKey(const ValueKey('tv-parental-set-pin-button')));
      await tester.pumpAndSettle();

      expect(find.text('Set 4-Digit Parental PIN'), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-pin-cancel-button')), findsOneWidget);

      // Tap Cancel
      await tester.tap(find.byKey(const ValueKey('tv-pin-cancel-button')));
      await tester.pumpAndSettle();

      expect(find.text('Set 4-Digit Parental PIN'), findsNothing);
    });

    testWidgets('TvPinEntryDialog enters 4 digits and sets PIN', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          child: const TvPinEntryDialog(
            title: 'Set PIN',
            isSettingPin: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter 1, 2, 3, 4
      await tester.tap(find.byKey(const ValueKey('tv-pin-key-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tv-pin-key-2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tv-pin-key-3')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tv-pin-key-4')));
      await tester.pumpAndSettle();

      final storedHash = await secureStore.read(key: 'parental_pin.hash');
      expect(storedHash, isNotNull);
      expect(storedHash!.length, 64);
    });

    testWidgets('toggles settings lock and displays locked channel count', (tester) async {
      // Pre-configure PIN and 2 locked channels
      final coordinator = ParentalPinCoordinator(
        secureStore: secureStore,
        prefs: prefs,
      );
      await coordinator.initialize();
      await coordinator.setPin('1234');
      await coordinator.toggleChannelLock('ch-1');
      await coordinator.toggleChannelLock('ch-2');

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Parental PIN Active'), findsOneWidget);
      expect(find.text('2 channels explicitly locked. Use channel menu to toggle.'), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-parental-change-pin-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-parental-clear-pin-button')), findsOneWidget);
      expect(find.byKey(const ValueKey('tv-parental-unlock-all-button')), findsOneWidget);

      // Toggle Settings Lock
      await tester.tap(find.byKey(const ValueKey('tv-parental-settings-lock-tile')));
      await tester.pumpAndSettle();

      expect(prefs.getBool('parental_pin.settings_locked'), isTrue);
    });
  });
}
