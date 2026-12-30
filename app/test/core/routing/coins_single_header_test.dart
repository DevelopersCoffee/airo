import 'package:airo_app/core/routing/app_router.dart';
import 'package:airo_app/features/coins/application/providers/dashboard_providers.dart';
import 'package:airo_app/features/coins/presentation/screens/coins_dashboard_screen.dart';
import 'package:airo_app/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/coins/coins_currency_test_overrides.dart';

void main() {
  for (final location in ['/money', '/money/dashboard']) {
    testWidgets('$location and pages opened from it show one header', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'is_logged_in': true});
      final prefs = await SharedPreferences.getInstance();
      final router = AppRouter.createRouter(
        moduleRegistry: buildMainModuleRegistry(),
        initialLocation: location,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coinsCurrencyProviderTestOverride(prefs),
            // The real dashboard leaves Drift stream timers behind at teardown.
            dashboardDataProvider.overrideWith(
              (ref) async => const DashboardData(),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Coins'), findsOneWidget);

      Navigator.of(tester.element(find.byType(CoinsDashboardScreen))).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text('Trip'))),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsOneWidget);
      expect(find.widgetWithText(AppBar, 'Trip'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Coins'), findsOneWidget);
    });
  }
}
