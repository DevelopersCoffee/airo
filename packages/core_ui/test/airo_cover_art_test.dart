import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    home: Center(child: SizedBox.square(dimension: 120, child: child)),
  );

  tearDown(() {
    AiroPersistentImages.providerBuilder = null;
    AiroNetworkImageLoadLimiter.instance.maxConcurrent = null;
  });

  test('initials come from the first two real words', () {
    expect(AiroCoverArt.initialsFor('Carefree Morning Song'), 'CM');
    expect(AiroCoverArt.initialsFor('Reflection & Breathing'), 'RB');
    expect(AiroCoverArt.initialsFor('(Intro) night'), 'IN');
    expect(AiroCoverArt.initialsFor('monkeys'), 'M');
    expect(AiroCoverArt.initialsFor('  '), '?');
    expect(AiroCoverArt.initialsFor('🎵'), '?');
  });

  test('colours are stable and keep white initials readable', () {
    expect(
      AiroCoverArt.coloursFor(' Local Forecast '),
      AiroCoverArt.coloursFor('local forecast'),
    );
    for (var i = 0; i < 2000; i++) {
      final (light, dark) = AiroCoverArt.coloursFor('song $i');
      for (final colour in [light, dark]) {
        final contrast = 1.05 / (colour.computeLuminance() + 0.05);
        // WCAG AA for large text.
        expect(contrast, greaterThan(3), reason: 'song $i: $colour');
      }
    }
  });

  testWidgets('missing artwork shows initials, or an icon when given', (
    tester,
  ) async {
    await tester.pumpWidget(wrap(const AiroCoverArt(title: 'Night Echo')));
    expect(find.text('NE'), findsOneWidget);

    await tester.pumpWidget(
      wrap(const AiroCoverArt(title: 'Night Echo', icon: Icons.mic)),
    );
    expect(find.text('NE'), findsNothing);
    expect(find.byIcon(Icons.mic), findsOneWidget);
  });

  testWidgets('artwork that fails to load falls back to the same cover', (
    tester,
  ) async {
    // Widget tests answer every HTTP request with a 400.
    await tester.pumpWidget(
      wrap(
        const AiroCoverArt(
          title: 'Night Echo',
          imageUrl: 'https://example.com/cover.jpg',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('NE'), findsOneWidget);
  });

  testWidgets('uses the shell disk cache when one is installed', (
    tester,
  ) async {
    final requested = <String>[];
    AiroPersistentImages.providerBuilder = (url, scale) {
      requested.add(url);
      return NetworkImage(url, scale: scale);
    };
    await tester.pumpWidget(
      wrap(
        const AiroCoverArt(title: 'A', imageUrl: 'https://example.com/a.jpg'),
      ),
    );
    expect(requested, contains('https://example.com/a.jpg'));

    // Images that did not opt in keep the memory-only path.
    requested.clear();
    await tester.pumpWidget(
      wrap(const AiroNetworkImage(url: 'https://example.com/b.jpg')),
    );
    expect(requested, isEmpty);
  });

  testWidgets('is decorative unless it is given a label', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(wrap(const AiroCoverArt(title: 'Night Echo')));
    expect(find.bySemanticsLabel('NE'), findsNothing);

    await tester.pumpWidget(
      wrap(
        const AiroCoverArt(title: 'Night Echo', semanticLabel: 'Night Echo'),
      ),
    );
    expect(find.bySemanticsLabel('Night Echo'), findsOneWidget);
    semantics.dispose();
  });
}
