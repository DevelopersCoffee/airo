import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_haptics/platform_haptics.dart';
import 'package:platform_haptics/testing.dart';

void main() {
  late FakeAiroHapticPlatform fake;

  setUp(() async {
    fake = FakeAiroHapticPlatform();
    AiroHapticsPlatform.instance = fake;
    await AiroHaptics.updateSettings(const AiroHapticSettings());
    fake.invocations.clear();
  });

  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    AiroTapHaptics(
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );

  int ticks() => fake.invocations.length;

  testWidgets('ticks once when a button is tapped', (tester) async {
    await pump(
      tester,
      Center(
        child: FilledButton(onPressed: () {}, child: const Text('Save')),
      ),
    );
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(ticks(), 1);
  });

  testWidgets('ticks for a list row', (tester) async {
    await pump(tester, ListTile(title: const Text('Row'), onTap: () {}));
    await tester.tap(find.text('Row'));
    await tester.pump();
    expect(ticks(), 1);
  });

  testWidgets('ticks for a switch', (tester) async {
    await pump(tester, Switch(value: false, onChanged: (_) {}));
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(ticks(), 1);
  });

  testWidgets('stays silent for disabled controls and empty space', (
    tester,
  ) async {
    await pump(
      tester,
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {},
        child: const Center(
          child: FilledButton(onPressed: null, child: Text('Save')),
        ),
      ),
    );
    await tester.tap(find.text('Save'), warnIfMissed: false);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    expect(ticks(), 0);
  });

  testWidgets('stays silent when a scroll starts on a control', (tester) async {
    await pump(
      tester,
      ListView(
        children: [
          for (var i = 0; i < 40; i++)
            ListTile(title: Text('Row $i'), onTap: () {}),
        ],
      ),
    );
    await tester.drag(find.text('Row 5'), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(ticks(), 0);
  });

  testWidgets('stays silent for a mouse', (tester) async {
    await pump(
      tester,
      Center(
        child: FilledButton(onPressed: () {}, child: const Text('Save')),
      ),
    );
    await tester.tap(find.text('Save'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(ticks(), 0);
  });

  testWidgets('does not add a tick to a control with its own effect', (
    tester,
  ) async {
    await pump(
      tester,
      Center(
        child: FilledButton(
          onPressed: () {
            AiroTapHaptics.markHandled();
            unawaited(AiroHaptics.confirm());
          },
          child: const Text('Play'),
        ),
      ),
    );
    await tester.tap(find.text('Play'));
    await tester.pump();
    expect(ticks(), 1);
  });
}
