import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      theme: AiroTheme.defaultDark,
      home: Scaffold(body: child),
    ),
  );
  const glass = AiroGlass(child: Text('Panel'));

  testWidgets('blurs what is behind it', (tester) async {
    await pump(tester, glass);
    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('does not blur where the scope turns it off', (tester) async {
    await pump(tester, const AiroGlassScope(blur: false, child: glass));
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Panel'), findsOneWidget);
  });

  testWidgets('does not blur in high contrast', (tester) async {
    await pump(
      tester,
      const MediaQuery(data: MediaQueryData(highContrast: true), child: glass),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('a glass sheet sizes to its content and closes', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showAiroGlassSheet<void>(
            context: context,
            builder: (_) => const SizedBox(height: 120, child: Text('Sheet')),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AiroGlass)).height, lessThan(200));
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('Sheet'), findsNothing);
  });
}
