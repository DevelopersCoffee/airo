import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<int> swipes;
  setUp(() => swipes = []);

  Future<void> pumpTabs(
    WidgetTester tester, {
    int initial = 0,
    bool enabled = true,
    Widget? first,
    TextDirection direction = TextDirection.ltr,
  }) async {
    var index = initial;
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: StatefulBuilder(
            builder: (context, setState) => AiroSwipeTabs(
              index: index,
              // Child 1 is not in the tab bar.
              swipeOrder: const [0, 2, 3],
              swipeEnabled: enabled,
              onSwipe: (target) {
                swipes.add(target);
                setState(() => index = target);
              },
              children: [
                first ?? const Center(child: Text('A')),
                const Center(child: Text('Hidden')),
                const Center(child: Text('B')),
                const Center(child: Text('C')),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final area = find.byType(AiroSwipeTabs);

  testWidgets('dragging left opens the next tab in the bar', (tester) async {
    await pumpTabs(tester);
    await tester.drag(area, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(swipes, [2]);
    expect(find.text('B'), findsOneWidget);
    expect(find.text('A'), findsNothing);
  });

  testWidgets('a short drag shows the neighbor, then returns', (tester) async {
    await pumpTabs(tester);
    final gesture = await tester.startGesture(tester.getCenter(area));
    await gesture.moveBy(const Offset(-40, 0));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(find.text('B'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(swipes, isEmpty);
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsNothing);
  });

  testWidgets('a quick flick is enough', (tester) async {
    await pumpTabs(tester, initial: 2);
    await tester.fling(area, const Offset(120, 0), 1500);
    await tester.pumpAndSettle();
    expect(swipes, [0]);
  });

  testWidgets('stops at the first and last tab', (tester) async {
    await pumpTabs(tester);
    await tester.drag(area, const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(swipes, isEmpty);
    expect(tester.getCenter(find.text('A')).dx, 400);
  });

  testWidgets('follows the reading direction', (tester) async {
    await pumpTabs(tester, direction: TextDirection.rtl);
    await tester.drag(area, const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(swipes, [2]);
  });

  testWidgets('a horizontal list inside a tab keeps its swipe', (tester) async {
    await pumpTabs(
      tester,
      first: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < 20; i++) SizedBox(width: 200, key: ValueKey(i)),
        ],
      ),
    );
    await tester.drag(find.byType(ListView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(swipes, isEmpty);
  });

  testWidgets('does nothing when swiping is off', (tester) async {
    await pumpTabs(tester, enabled: false);
    await tester.drag(area, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(swipes, isEmpty);
  });
}
