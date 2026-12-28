import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FocusNode region;
  setUp(() => region = FocusNode(canRequestFocus: false, skipTraversal: true));
  tearDown(() => region.dispose());

  Widget host(List<Widget> children) => MaterialApp(
    home: Focus(
      focusNode: region,
      canRequestFocus: false,
      skipTraversal: true,
      child: Stack(children: children),
    ),
  );

  Widget stop(String label, Rect rect) => Positioned.fromRect(
    rect: rect,
    child: Focus(debugLabel: label, child: const SizedBox.expand()),
  );

  testWidgets('prefers the left of the top row even when a taller control '
      'beside it starts higher', (tester) async {
    await tester.pumpWidget(
      host([
        stop('below', const Rect.fromLTWH(0, 100, 50, 40)),
        stop('tall right', const Rect.fromLTWH(200, 0, 50, 80)),
        stop('short left', const Rect.fromLTWH(0, 20, 50, 40)),
      ]),
    );
    expect(focusFirstInRegion(region), isTrue);
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'short left');
  });

  testWidgets('reports an empty or removed region', (tester) async {
    await tester.pumpWidget(host([]));
    expect(focusFirstInRegion(region), isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(focusFirstInRegion(region), isFalse);
  });
}
