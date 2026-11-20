import 'package:airo_app/features/coins/presentation/screens/coins_privacy_disclosure_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CoinsPrivacyDisclosureSheet renders all privacy disclosures', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => CoinsPrivacyDisclosureSheet.show(context),
                child: const Text('Open Disclosure'),
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Disclosure'));
    await tester.pumpAndSettle();

    expect(find.text('Private by Architecture'), findsOneWidget);
    expect(
      find.text('The AI never sees your money leave your phone.'),
      findsOneWidget,
    );
    expect(find.text('Personal Storage Stays Local'), findsOneWidget);
    expect(find.text('Shared Groups: Local by Default'), findsOneWidget);
    expect(find.text('Model Residency & Space Controls'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Understood'), 100);
    expect(find.byType(FilledButton), findsOneWidget);

    await tester.tap(find.text('Understood'));
    await tester.pumpAndSettle();

    expect(find.text('Private by Architecture'), findsNothing);
  });
}
