import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AiroSkeletonPulse owns a single opacity for all boxes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiroSkeletonPulse(
            child: const Row(
              children: [
                AiroSkeletonBox(width: 40, height: 20),
                AiroSkeletonBox(width: 40, height: 20),
                AiroSkeletonBox(width: 40, height: 20),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(AiroSkeletonBox), findsNWidgets(3));
    // One Opacity from the pulse ancestor — never one controller per box.
    expect(
      find.descendant(
        of: find.byType(AiroSkeletonPulse),
        matching: find.byType(Opacity),
      ),
      findsOneWidget,
    );
  });

  testWidgets('reduced motion keeps skeleton opacity static', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          home: Scaffold(
            body: AiroSkeletonPulse(
              child: const AiroSkeletonBox(width: 80, height: 24),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final first = tester.widget<Opacity>(find.byType(Opacity)).opacity;
    await tester.pump(const Duration(milliseconds: 450));
    final second = tester.widget<Opacity>(find.byType(Opacity)).opacity;
    expect(second, first);
  });
}
