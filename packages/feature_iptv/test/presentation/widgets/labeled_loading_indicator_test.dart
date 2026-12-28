import 'package:feature_iptv/presentation/widgets/labeled_loading_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('shows the loading label without inventing progress', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(const LabeledLoadingIndicator(label: 'Loading channels...')),
    );

    expect(find.text('Loading channels...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      find.byKey(const ValueKey('labeled-loading-progress')),
      findsNothing,
    );

    final indicator = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(indicator.value, isNull);
  });

  testWidgets('shows progress text and determinate value when provided', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        const LabeledLoadingIndicator(
          label: 'Loading playlist...',
          progressText: '2,300 / 10,000 channels',
          progress: 0.23,
        ),
      ),
    );

    expect(find.text('Loading playlist...'), findsOneWidget);
    expect(find.text('2,300 / 10,000 channels'), findsOneWidget);

    final indicator = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(indicator.value, closeTo(0.23, 0.001));
  });
}
