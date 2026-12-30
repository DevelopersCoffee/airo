import 'package:airo_app/core/routing/app_router.dart';
import 'package:airo_app/features/coins/application/providers/dashboard_providers.dart';
import 'package:airo_app/features/coins/presentation/screens/coins_dashboard_screen.dart';
import 'package:airo_app/main.dart';
import 'package:feature_mind/feature_mind.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/coins/coins_currency_test_overrides.dart';

void main() {
  Future<void> settle(WidgetTester tester) async {
    // Not pumpAndSettle: game and chat screens keep animating.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpApp(WidgetTester tester, String location) async {
    tester.view.physicalSize = const Size(560, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Unanswered, this channel leaves a timeout timer behind at teardown.
    const geminiNano = MethodChannel('com.airo.gemini_nano');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      geminiNano,
      (call) async =>
          call.method == 'getDeviceInfo' ? <String, Object?>{} : false,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(geminiNano, null));
    SharedPreferences.setMockInitialValues({
      'is_logged_in': true,
      'selected_assistant_model_id': _model.id,
    });
    final prefs = await SharedPreferences.getInstance();
    final registry = buildMainModuleRegistry();
    final router = AppRouter.createRouter(
      moduleRegistry: registry,
      initialLocation: location,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...registry.allProviderOverrides,
          coinsCurrencyProviderTestOverride(prefs),
          // The real dashboard leaves Drift stream timers behind at teardown.
          dashboardDataProvider.overrideWith(
            (ref) async => const DashboardData(),
          ),
          assistantModelLibraryProvider.overrideWith((ref) async => _library),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle(tester);
  }

  void expectOnlyHeader(String title) {
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.widgetWithText(AppBar, title), findsOneWidget);
  }

  for (final location in ['/money', '/money/dashboard']) {
    testWidgets('$location and pages opened from it show one header', (
      tester,
    ) async {
      await pumpApp(tester, location);
      expectOnlyHeader('Coins');

      Navigator.of(tester.element(find.byType(CoinsDashboardScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text('Trip'))),
        ),
      );
      await settle(tester);
      expectOnlyHeader('Trip');

      await tester.binding.handlePopRoute();
      await settle(tester);
      expectOnlyHeader('Coins');
    });
  }

  testWidgets('a game opened from Arena shows only its own header', (
    tester,
  ) async {
    await pumpApp(tester, '/games');
    expectOnlyHeader('Arena');

    await tester.ensureVisible(find.text('Chess').first);
    await tester.tap(find.text('Chess').first);
    await settle(tester);
    expectOnlyHeader('Chess Master');

    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expectOnlyHeader('Arena');
  });

  testWidgets('Mind Models shows only its own header', (tester) async {
    await pumpApp(tester, '/mind/models');
    expectOnlyHeader('Intelligence');
    // Let the device memory lookup time out before teardown.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('AI Chat has one bar with Back and its own menu', (tester) async {
    await pumpApp(tester, '/mind');
    expectOnlyHeader('Mind');

    await tester.tap(find.text('AI Chat'));
    await settle(tester);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await settle(tester);
    expectOnlyHeader('Mind');
  });
}

const _model = AssistantModelCandidate(
  id: geminiNanoAssistantModelId,
  name: 'Gemini Nano',
  runtime: 'AICore on-device',
  description: 'System runtime',
  bestFor: [AssistantTask.chat],
  tags: ['Local'],
  privacyLabel: 'Prompt stays on device',
  sizeLabel: 'System managed',
  available: true,
  actionLabel: 'Start',
  local: true,
);

const _library = AssistantModelLibraryState(
  task: AssistantTask.chat,
  deviceLabel: 'Google Pixel 9',
  platformLabel: 'ANDROID',
  candidates: [_model],
  recommended: _model,
  defaultPackages: {},
);
