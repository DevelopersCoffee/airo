import 'package:airo_app/core/onboarding/onboarding_controller.dart';
import 'package:airo_app/core/onboarding/welcome_screen.dart';
import 'package:airo_app/core/providers/app_theme_provider.dart';
import 'package:core_ui/core_ui.dart';
import 'package:feature_iptv/feature_iptv.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SharedPreferences> prefsWith(Map<String, Object> values) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  group('OnboardingController', () {
    test('is needed on a first launch until it is completed', () async {
      final prefs = await prefsWith({});
      final controller = OnboardingController.fromPreferences(prefs);
      expect(controller.state, isTrue);

      controller.complete();
      expect(controller.state, isFalse);
      expect(OnboardingController.fromPreferences(prefs).state, isFalse);
    });

    test('is still needed after a first launch was closed half way', () async {
      final prefs = await prefsWith({});
      OnboardingController.fromPreferences(prefs);
      await prefs.setString('written_by_startup', 'x');
      expect(OnboardingController.fromPreferences(prefs).state, isTrue);
    });

    test('is not shown to someone updating the app', () async {
      final prefs = await prefsWith({'airo_app_theme_id': 'cyber'});
      expect(OnboardingController.fromPreferences(prefs).state, isFalse);
    });
  });

  group('WelcomeScreen', () {
    late SharedPreferences prefs;
    late int finished;

    Future<ProviderContainer> pump(
      WidgetTester tester, {
      bool tenFoot = false,
      Size size = const Size(412, 915),
      double textScale = 1,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      prefs = await prefsWith({});
      finished = 0;
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          onboardingNeededProvider.overrideWith(
            (ref) => OnboardingController.fromPreferences(prefs),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AiroTheme.defaultDark,
            home: WelcomeScreen(
              content: tenFoot
                  ? WelcomeContent.aikaStream
                  : WelcomeContent.airo,
              tenFoot: tenFoot,
              onDone: () => finished++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('leads through every page and finishes', (tester) async {
      final container = await pump(tester);
      expect(find.text('Welcome to Airo'), findsOneWidget);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('What you can do'), findsOneWidget);

      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Make it yours'), findsOneWidget);

      await tester.tap(find.text('Airo Classic'));
      await tester.pumpAndSettle();
      expect(container.read(appThemeProvider), AppThemeId.classic);

      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(finished, 1);
      expect(container.read(onboardingNeededProvider), isFalse);
    });

    testWidgets('can be skipped', (tester) async {
      final container = await pump(tester);
      await tester.tap(find.text('Skip'));
      await tester.pump();
      expect(finished, 1);
      expect(container.read(onboardingNeededProvider), isFalse);
    });

    testWidgets('Back returns to the previous page', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Welcome to Airo'), findsOneWidget);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await pump(tester, size: const Size(320, 568), textScale: 2);
      for (var page = 0; page < 2; page++) {
        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      expect(find.text('Get started'), findsOneWidget);
    });

    testWidgets('a remote can choose a theme and finish', (tester) async {
      final container = await pump(
        tester,
        tenFoot: true,
        size: const Size(960, 540),
      );
      expect(find.text('Vibration on tap'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      // Nothing on this page scrolls with a remote, so it all has to fit.
      final page = tester.state<ScrollableState>(
        find.ancestor(
          of: find.text('How it works'),
          matching: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axis == Axis.vertical,
          ),
        ),
      );
      expect(page.position.maxScrollExtent, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Make it yours'), findsOneWidget);

      final before = container.read(appThemeProvider);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(container.read(appThemeProvider), isNot(before));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(finished, 1);
    });
  });
}
